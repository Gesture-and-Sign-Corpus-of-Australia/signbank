defmodule SignbankWeb.SignLive.Basic do
  use SignbankWeb, :live_view
  import SignbankWeb.SignComponents
  alias Signbank.Dictionary

  on_mount {SignbankWeb.UserAuth, :mount_current_scope}

  @per_page 50

  @impl true
  def mount(params, _session, socket) do
    id_gloss = Map.get(params, "id")
    search_term = Map.get(params, "q")
    handshape = Map.get(params, "hs")
    location = Map.get(params, "loc")

    # Logged-in users always see crude signs; anonymous users default to hidden until client preference arrives
    allow_crude_signs = if socket.assigns[:current_scope], do: true, else: false

    socket =
      assign(socket,
        error: nil,
        inexact_matches: [],
        query_params: persist_query_params(params),
        search_term: search_term,
        handshape: handshape,
        location: location,
        allow_crude_signs: allow_crude_signs,
        page: 1,
        total_pages: 1,
        total_matches: 0
      )

    # Request the localStorage value from the client
    socket = push_event(socket, "get_crude_preference", %{})

    socket =
      cond do
        # if we get handshape and/or location then ignore `q`
        handshape || location ->
          # TODO published? check against scope, if necessary; sign_order might already do it
          assign(socket,
            search_results:
              Dictionary.get_sign_by_phon_features!(
                handshape,
                location,
                socket.assigns.current_scope
              )
          )

        # If we don't have an ID gloss, then we want to disambiguate `q`
        id_gloss ->
          socket =
            if search_term do
              case keyword_search(
                     search_term,
                     socket.assigns.current_scope,
                     socket.assigns.allow_crude_signs
                   ) do
                # We don't care if results is [], the page will look fine either way
                {:ok, results} ->
                  assign(socket, search_results: results)

                {:multiple, results} ->
                  assign(socket,
                    search_results:
                      results
                      |> Enum.find(fn {kw, _, _} ->
                        # Treat the query as an exact keyword, so skip disambiguation
                        kw == search_term
                      end)
                      |> elem(1)
                      # HACK: deduplicate because a sign having two keywords with only different casing (i.e., FS:Q having "q" and "Q") it produced two results
                      |> Enum.dedup()
                  )
              end
            else
              socket
            end

          assign(socket, sign: load_sign(Map.get(params, "id"), socket.assigns.current_scope))

        # If we have an ID, then `q` is already an exact keyword and we're viewing a result
        true ->
          case keyword_search(
                 Map.get(params, "q"),
                 socket.assigns.current_scope,
                 socket.assigns.allow_crude_signs
               ) do
            {:ok, []} ->
              assign(
                socket,
                error: "No matches"
              )

            {:ok, results} ->
              assign(
                socket,
                search_results: results
              )

            {:multiple, inexact_matches} ->
              assign(
                socket,
                search_results: inexact_matches
              )
          end
      end

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    if :sign in Map.keys(assigns) do
      assigns =
        assign(assigns,
          sense_groups: definition_groups(assigns.sign),
          note_groups: note_groups(assigns.sign)
        )

      ~H"""
      <Layouts.app flash={@flash} current_scope={@current_scope} wide>
        <div
          id="crude-preference-handler"
          phx-hook="CrudePreferenceHandler"
          data-logged-in={@current_scope != nil}
        >
        </div>
        <h1 class="sr-only">
          {gettext("Auslan sign")}: {@sign.id_gloss_annotation || @sign.id_gloss}
        </h1>

        <%!-- Toolbar: matches + detailed view line up with the video column,
             prev/next with the definitions column. --%>
        <div class="grid gap-x-12 gap-y-3 pt-2 lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)] items-center">
          <div class="flex flex-wrap items-center justify-between gap-3">
            <.search_results
              current={@sign.id_gloss}
              search_results={assigns[:search_results]}
              query_params={@query_params}
              sign={@sign}
              current_scope={@current_scope}
            />
            <.view_link sign={@sign} view={:basic} class="ml-auto" />
          </div>
          <div class="flex lg:justify-end">
            <.entry_nav sign={@sign} current_scope={@current_scope} show_view_link={false} />
          </div>
        </div>

        <div :if={!@sign.published} class="bg-striped rounded-box px-3 py-2 text-sm font-bold">
          {gettext("This entry is not published.")}
        </div>

        <div :if={@sign.sense_number} role="note" class="alert alert-info alert-soft text-sm">
          <.icon name="hero-information-circle" class="size-5 shrink-0" />
          <span :if={@sign.sense_number == 1}>
            {gettext(
              "This sign has two or more completely separate meanings. Click Next to see the other ones."
            )}
          </span>
          <span :if={@sign.sense_number > 1}>
            {gettext(
              "This sign has two or more completely separate meanings. Click Next and Previous to see the other ones."
            )}
          </span>
        </div>

        <%!-- Stacks on mobile as: video, keyword, definitions, notes. --%>
        <div class="grid gap-x-12 gap-y-8 pt-2 lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)] items-start">
          <div class="flex flex-col gap-4 min-w-0">
            <.live_component
              module={VideoScroller}
              counter={0}
              id={@sign.id}
              sign={@sign}
              query_params={@query_params}
            />
            <.keywords sign={@sign} search_term={assigns.query_params["q"]} />
            <.live_component
              module={SignbankWeb.CorpusExamples}
              id={"#{@sign.id}_corpus_examples"}
              gloss={@sign.id_gloss_annotation}
              version={:modal}
            />
            <.suggested_signs suggested_signs={@sign.suggested_signs} />
          </div>

          <div class="flex flex-col gap-6 min-w-0">
            <.sign_definition :if={@sense_groups != []} groups={@sense_groups} />
            <.usage_note :for={{type, notes} <- @note_groups} type={type} notes={notes} />
          </div>
        </div>

        <.related_signs
          related_signs={assigns[:related_signs] || []}
          filter={assigns[:related_filter] || :all}
          page={assigns[:related_page] || 1}
          query_params={@query_params}
        />
      </Layouts.app>
      """
    else
      ~H"""
      <Layouts.app flash={@flash} current_scope={@current_scope}>
        <div
          id="crude-preference-handler"
          phx-hook="CrudePreferenceHandler"
          data-logged-in={@current_scope != nil}
        >
        </div>
        <%= if @error do %>
          <%!-- TODO: this needs styling --%>
          <div class="prose lg:prose-xl">
            <p>
              There is no exact match to the word you typed.
            </p>
            <p>
              There are three main reasons why there may be no match:
              <ol>
                <li>
                  There really is no Auslan sign for which that word is a good translation (you may need to fingerspell the word).
                </li>
                <li>
                  You have mis-typed the word or you have added unnecessary word endings. Follow these search tips:
                  <ul>
                    <li>type only the first few letters of a word</li>
                    <li>type words with no word endings like ‘ing’, ‘ed’, or ‘s’.</li>
                  </ul>
                </li>

                <li>
                  The match is blocked in the public view of Auslan Signbank because the word/sign is obscene or offensive in English or Auslan, or both. (Schools and parents have repeatedly requested that these type of words/signs be only visible to registered users.) If you login or register with Signbank, you will then be able to find these matching words/signs if they exist in Auslan.
                </li>
              </ol>
            </p>
          </div>
        <% else %>
          <%= if @total_matches > 0  and @search_term != nil and @search_term != "" do %>
            <div>
              {@total_matches} close matches found <hr />
              <ul class="keyword-disambig columns-[10rem] gap-x-8 gap-y-1">
                <%= for {keyword, matches, any_published} <- @inexact_matches do %>
                  <li class={[
                    if(!any_published, do: "after:content-['*'] after:font-xl after:ml-[-0.2em]")
                  ]}>
                    <a
                      id={"#{keyword}__disambig_link"}
                      class="hover:underline cursor-pointer"
                      href={
                        ~p"/dictionary/sign/#{Enum.at(matches, 0)}?#{%{@query_params | "q" => keyword}}"
                      }
                      phx-click="disambiguate"
                      phx-value-keyword={keyword}
                    >
                      {keyword}
                    </a>
                  </li>
                <% end %>
              </ul>
              <.pagination page={@page} total_pages={@total_pages} query_params={@query_params} />
            </div>
          <% end %>
        <% end %>
      </Layouts.app>
      """
    end
  end

  @impl true
  def handle_params(%{"id" => id_gloss} = params, _url, socket) do
    sign = load_sign(id_gloss, socket.assigns.current_scope)

    {:noreply,
     assign(
       socket,
       sign: sign,
       related_signs: load_related_signs(sign, socket.assigns.current_scope),
       related_filter: :all,
       related_page: 1
     )}
  end

  @impl true
  def handle_params(params, _url, socket) do
    socket =
      socket
      |> assign(:inexact_matches, [])

    search_term = Map.get(params, "q")
    handshape = Map.get(params, "hs")
    location = Map.get(params, "loc")

    # Parses "page" from the URL, defaulting to 1 if missing or invalid.
    page =
    case Integer.parse(Map.get(params, "page", "1")) do
      {n, _} when n > 0 -> n
      _ -> 1
    end

    if handshape || location do
      case Dictionary.get_sign_by_phon_feature!(persist_query_params(params)) do
        [] ->
          {:noreply, assign(socket, :error, gettext("No matches found."))}

        [first | _] ->
          {:noreply,
           push_patch(socket,
             to: ~p"/dictionary/sign/#{first.id_gloss}?#{persist_query_params(params)}"
           )}
      end
    else
      socket =
        assign(
          socket,
          # TODO: check what the page title is/should be
          # page_title: page_title(socket.assigns.live_action),
          handshape: handshape,
          location: location,
          search_term: search_term,
          query_params: persist_query_params(params),
          page: page
        )

      # TODO: we need to use `n` to get to a specific match number, but right now we can't
      # see other matches and they're not sorted properly anyway
      case Dictionary.fuzzy_find_keyword(
             search_term,
             socket.assigns.current_scope,
             socket.assigns.allow_crude_signs
           ) do
        # if we match a keyword exactly, and its the only match, jump straight to results
        [{^search_term, matches, all_published}] ->
          socket =
            assign(
              socket,
              sign: Enum.at(matches, 0)
            )

          # TODO: figure out how to make this not redirect
          {:noreply,
           push_patch(socket,
             to: ~p"/dictionary/sign/#{Enum.at(matches, 0)}?#{%{"q" => search_term}}"
           )}

        [] ->
          {:noreply, assign(socket, :error, "No results found.")}

        inexact_matches ->
        result = paginate_matches(inexact_matches, page, @per_page)

        {:noreply,
        assign(socket,
          inexact_matches: result.entries,
          page: result.page,
          total_pages: result.total_pages,
          total_matches: result.total_matches
        )}
      end
    end
  end

  @impl true
  def handle_event("related_filter", %{"type" => type}, socket) do
    filter =
      Enum.find([:all | Dictionary.SignRelation.relation_types()], :all, &(Atom.to_string(&1) == type))

    {:noreply, assign(socket, related_filter: filter, related_page: 1)}
  end

  def handle_event("related_page", %{"page" => page}, socket) do
    page =
      case Integer.parse(to_string(page)) do
        {n, _} when n >= 1 -> n
        _ -> 1
      end

    # related_signs/1 clamps the page to the last one
    {:noreply, assign(socket, related_page: page)}
  end

  def handle_event("update_crude_preference", %{"allow_crude" => allow_crude}, socket) do
    crude_preference = allow_crude == "true"
    {:noreply, assign(socket, :allow_crude_signs, crude_preference)}
  end

  @impl true
  def handle_event(
        "crude_preference_received",
        %{"allow_crude_signs" => allow_crude_signs},
        socket
      ) do
    # Logged-in users always see crude signs; ignore client/localStorage
    allow = if socket.assigns[:current_scope], do: true, else: allow_crude_signs

    socket = assign(socket, :allow_crude_signs, allow)

    socket =
      if socket.assigns.search_term && socket.assigns.search_term != "" do
        case keyword_search(socket.assigns.search_term, socket.assigns.current_scope, allow) do
          {:ok, results} ->
            assign(socket, search_results: results)

          {:multiple, inexact_matches} ->
            result = paginate_matches(inexact_matches, socket.assigns.page, @per_page)

          assign(socket,
            inexact_matches: result.entries,
            page: result.page,
            total_pages: result.total_pages,
            total_matches: result.total_matches
          )
          _ ->
            socket
        end
      else
        socket
      end

    {:noreply, socket}
  end

  @impl true
  def handle_event("disambiguate", %{"keyword" => keyword}, socket) do
    {_kw, search_results, _all_published} =
      Enum.find(
        socket.assigns.inexact_matches,
        fn {kw, _signs, _all_published} ->
          kw == keyword
        end
      )

    # TODO: handle failure
    sign =
      Dictionary.get_sign_by_id_gloss(Enum.at(search_results, 0), socket.assigns.current_scope)

    # socket =
    #   assign(
    #     socket,
    #     # TODO: check what the page title is/should be
    #     # page_title: page_title(socket.assigns.live_action),
    #     sign: sign,
    #     search_results: search_results,
    #     search_term: keyword
    #   )

    {:noreply, socket}
  end

  def keyword_search(search_term, current_scope, allow_crude_signs \\ false) do
    case Dictionary.fuzzy_find_keyword(search_term, current_scope, allow_crude_signs) do
      # if we match a keyword exactly, and its the only match, jump straight to results
      [{^search_term, matches, _all_published}] ->
        {:ok, matches}

      [] ->
        {:ok, []}

      inexact_matches ->
        {:multiple, inexact_matches}
    end
  end

  def load_sign(id_gloss, current_scope) do
    case Dictionary.get_sign_by_id_gloss(id_gloss, current_scope) do
      %Dictionary.Sign{} = sign -> sign
      _ -> nil
    end
  end

  def load_related_signs(%Dictionary.Sign{} = sign, current_scope),
    do: Dictionary.list_related_signs(sign, current_scope)

  def load_related_signs(_sign, _current_scope), do: []

  def persist_query_params(params) do
    Map.filter(params, fn {key, val} -> key in ["hs", "loc", "q", "page"] and val not in ["", nil] end)
  end

  # TODO: fix the page title
  defp page_title(:show), do: gettext("Show sign")
  defp page_title(:edit), do: gettext("Edit sign")

  defp keywords(assigns) do
    ~H"""
    <p :if={@sign.keywords != []} class="text-base">
      <span class="text-base-content/70">
        {ngettext("Keyword:", "Keywords:", Enum.count(@sign.keywords))}
      </span>
      <%= for {%{text: keyword}, i} <- Enum.with_index(@sign.keywords) do %>
        <span class={[
          @search_term && String.downcase(keyword) == String.downcase(@search_term) && "font-bold"
        ]}>{keyword}</span><span :if={i < Enum.count(@sign.keywords) - 1}>,</span>
      <% end %>
    </p>
    """
  end

  attr :suggested_signs, :list, required: true

  defp suggested_signs(assigns) do
    ~H"""
    <section :if={@suggested_signs != []} aria-labelledby="suggested-signs-heading">
      <h2 id="suggested-signs-heading" class="text-sm font-bold text-base-content/70 mb-2">
        {gettext("Suggested signs")}
      </h2>
      <ul class="flex flex-wrap gap-2">
        <li :for={suggestion <- Enum.sort_by(@suggested_signs, & &1.url)}>
          <.modal id={"suggesed_sign_modal_#{suggestion.id}"}>
            <video controls autoplay muted class="w-full md:mx-auto md:mt-8 md:w-4/5">
              <source src={"#{Application.fetch_env!(:signbank, :media_url)}/#{suggestion.url}"} />
            </video>
            <p :if={suggestion.description} class="mt-2">
              {suggestion.description}
            </p>
          </.modal>
          <%!-- a real button so the thumbnail is reachable by keyboard --%>
          <button
            type="button"
            class="block rounded-box overflow-hidden border border-base-300 hover:border-base-content/40 focus-visible:outline-2 focus-visible:outline-offset-2"
            onclick={"suggesed_sign_modal_#{suggestion.id}.showModal()"}
            aria-label={suggestion.description || gettext("Play suggested sign")}
          >
            <%!-- with preload="metadata" this functions as a thumbnail, although its not ideal --%>
            <video preload="metadata" muted width="100" tabindex="-1" class="pointer-events-none">
              <source src={"#{Application.fetch_env!(:signbank, :media_url)}/#{suggestion.url}"} />
            </video>
          </button>
        </li>
      </ul>
    </section>
    """
  end

  attr :groups, :list, required: true, doc: "`[{role, [%Definition{}]}]`, notes excluded"

  # "Sign Definition" card: senses numbered within each role, with the
  # "English = ..." tail of each definition on its own line.
  defp sign_definition(assigns) do
    groups =
      for {role, defs} <- assigns.groups do
        {role, Enum.map(defs, fn d -> {d, split_english(d.text)} end)}
      end

    assigns =
      assign(assigns,
        groups: groups,
        count: groups |> Enum.map(fn {_, defs} -> length(defs) end) |> Enum.sum()
      )

    ~H"""
    <section aria-labelledby="sign-definition-heading" class="definitions flex flex-col gap-3">
      <div class="flex items-baseline justify-between gap-4">
        <h2 id="sign-definition-heading" class="text-2xl font-bold text-purple">
          {gettext("Sign Definition")}
        </h2>
        <span class="text-sm text-base-content/60 whitespace-nowrap">
          {ngettext("%{count} definition", "%{count} definitions", @count)}
        </span>
      </div>
      <div
        :for={{role, defs} <- @groups}
        class="definition overflow-hidden rounded-2xl border border-base-300 bg-white"
      >
        <h3 class="border-b border-base-300 bg-[#ebe8f6] px-5 py-3 text-lg font-bold text-purple">
          {role |> definition_role_to_string() |> String.capitalize()}
        </h3>
        <ol class="definition__senses divide-y divide-base-300 px-5">
          <li
            :for={{{definition, {sense, english}}, i} <- Enum.with_index(defs, 1)}
            class="flex gap-4 py-4"
          >
            <span
              :if={length(defs) > 1}
              aria-hidden="true"
              class="mt-0.5 grid size-7 shrink-0 place-items-center rounded-md bg-[#ebe8f6] text-sm font-bold text-purple"
            >
              {i}
            </span>
            <div class="min-w-0 leading-relaxed">
              <p class="flex items-start gap-2">
                <.icon
                  :if={not definition.published}
                  name="hero-eye-slash"
                  class="size-5 shrink-0 mt-0.5"
                />
                <span :if={not definition.published} class="sr-only">{gettext("Unpublished:")}</span>
                <span>{sense}</span>
              </p>
              <p :if={english} class="mt-2 text-sm text-base-content/60 [&_b]:text-purple">
                {Phoenix.HTML.raw(english)}
              </p>
              <video
                :if={definition.url}
                id={definition.url}
                controls
                muted
                width="200"
                class="mt-2 rounded-sm"
                phx-hook="VideoAutoplay"
              >
                <source src={"#{Application.fetch_env!(:signbank, :media_url)}/#{definition.url}"} />
              </video>
            </div>
          </li>
        </ol>
      </div>
    </section>
    """
  end

  attr :type, :atom, required: true, doc: "a `Signbank.Dictionary.Note` type"
  attr :notes, :list, required: true
  attr :class, :any, default: nil

  # Yellow callout for a sign's notes (from the notes table), one per note type.
  defp usage_note(assigns) do
    ~H"""
    <section
      aria-labelledby={"note-heading-#{@type}"}
      class={["flex gap-4 rounded-2xl bg-[#fdf3c8] p-6", @class]}
    >
      <span
        aria-hidden="true"
        class="grid size-9 shrink-0 place-items-center rounded-full bg-[#f6d54a] text-[#5a4300]"
      >
        <.icon name="hero-information-circle" class="size-6" />
      </span>
      <div class="min-w-0">
        <h2 id={"note-heading-#{@type}"} class="font-bold text-[#4a3a00]">
          {if @type == :note, do: gettext("Usage note"), else: Dictionary.Note.type_to_string(@type)}
        </h2>
        <p :for={note <- @notes} class="mt-1 leading-relaxed text-[#4a3a00]">
          <.icon :if={not note.published} name="hero-eye-slash" class="size-4" />
          {Phoenix.HTML.raw(bold_glosses(note.text))}
        </p>
      </div>
    </section>
    """
  end

  # Notes refer to other signs by their gloss in capitals (e.g. "for FRUIT");
  # bold those words
  defp bold_glosses(nil), do: ""

  defp bold_glosses(text) do
    text
    |> Phoenix.HTML.html_escape()
    |> Phoenix.HTML.safe_to_string()
    |> then(&Regex.replace(~r/\b(\p{Lu}[\p{Lu}\d-]+)\b/u, &1, "<strong>\\1</strong>"))
  end

  @related_per_page 6

  attr :related_signs, :list, required: true, doc: "list of `{type, %Sign{}}`"
  attr :filter, :atom, default: :all
  attr :page, :integer, default: 1
  attr :query_params, :map, default: %{}

  # Grid of related-sign cards, filterable by relation type and paginated.
  # The filter and page live in the LiveView ("related_filter"/"related_page").
  defp related_signs(assigns) do
    counts = Enum.frequencies_by(assigns.related_signs, fn {type, _} -> type end)

    filtered =
      if assigns.filter == :all,
        do: assigns.related_signs,
        else: Enum.filter(assigns.related_signs, fn {type, _} -> type == assigns.filter end)

    total = length(filtered)
    pages = max(1, ceil(total / @related_per_page))
    page = assigns.page |> max(1) |> min(pages)
    first = (page - 1) * @related_per_page

    assigns =
      assign(assigns,
        tabs:
          [{:all, length(assigns.related_signs)}] ++
            for(type <- [:antonym, :synonym, :see_also], counts[type], do: {type, counts[type]}),
        shown: Enum.slice(filtered, first, @related_per_page),
        total: total,
        pages: pages,
        page: page,
        first: first
      )

    ~H"""
    <section
      :if={@related_signs != []}
      id="related-signs"
      aria-labelledby="related-signs-heading"
      aria-describedby="related-signs-help"
      class="border-t border-base-300 pt-10 mt-12"
    >
      <div class="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h2 id="related-signs-heading" class="text-3xl font-bold text-purple">
            {gettext("Related signs")}
          </h2>
          <p id="related-signs-help" class="mt-2 text-base-content/70">
            {gettext("Explore the synonyms, antonyms and other related signs.")}
          </p>
        </div>
        <div
          role="group"
          aria-label={gettext("Show related signs by type")}
          class="inline-flex flex-wrap gap-1 rounded-xl bg-[#ebe8f6] p-1"
        >
          <button
            :for={{type, count} <- @tabs}
            type="button"
            phx-click="related_filter"
            phx-value-type={type}
            aria-pressed={to_string(@filter == type)}
            class={[
              "inline-flex items-center gap-2 rounded-lg px-4 py-2 font-bold",
              if(@filter == type,
                do: "bg-purple text-white",
                else: "text-purple hover:bg-[#ebe8f6]"
              )
            ]}
          >
            {relation_label(type)} <span class="tabular-nums">{count}</span>
          </button>
        </div>
      </div>

      <ul class="mt-8 grid gap-8 sm:grid-cols-2 lg:grid-cols-3">
        <li
          :for={{type, related} <- @shown}
          id={"related_sign_#{type}_#{related.id}"}
          class="flex flex-col overflow-hidden rounded-2xl border border-base-300 bg-white"
        >
          <div class={["related-frame rounded-2xl p-2", "related-frame--#{type}"]}>
            <div class="relative aspect-video overflow-hidden rounded-xl bg-purple">
              <span class={[
                "related-chip absolute left-2 top-2 z-10 rounded-md px-2 py-0.5 text-sm",
                "related-chip--#{type}"
              ]}>
                {Dictionary.SignRelation.relation_to_string(type)}
              </span>
              <%= if related.active_video do %>
                <%!-- preload="metadata" shows the first frame without downloading the clip --%>
                <video
                  controls
                  muted
                  playsinline
                  preload="metadata"
                  class="size-full object-cover"
                  aria-label={gettext("Video of the sign %{gloss}", gloss: related_title(related))}
                >
                  <source src={"#{Application.fetch_env!(:signbank, :media_url)}/#{related.active_video.url}"} />
                </video>
              <% else %>
                <p class="grid size-full place-items-center text-sm text-white/70">
                  {gettext("This entry has no video")}
                </p>
              <% end %>
            </div>
          </div>
          <.link
            navigate={~p"/dictionary/sign/#{related.id_gloss}?#{@query_params}"}
            class="group flex items-center justify-between gap-3 px-6 py-5 hover:bg-purple/5"
          >
            <span class="min-w-0">
              <span class="block truncate text-2xl font-bold text-purple group-hover:underline">
                {related_title(related)}
              </span>
              <span :if={!related.published} class="badge badge-sm badge-warning badge-soft mt-1">
                {gettext("not published")}
              </span>
            </span>
            <.icon name="hero-arrow-up-right" class="size-5 shrink-0 text-purple" />
          </.link>
        </li>
      </ul>

      <nav
        aria-label={gettext("Related signs pages")}
        class="mt-8 flex flex-wrap items-center justify-between gap-4 border-t border-base-300 pt-6"
      >
        <p class="text-base-content/70" aria-live="polite">
          {gettext("Showing %{from}–%{to} of %{total} signs",
            from: min(@first + 1, @total),
            to: @first + length(@shown),
            total: @total
          )}
        </p>
        <div class="flex items-center gap-2">
          <button
            type="button"
            phx-click="related_page"
            phx-value-page={@page - 1}
            disabled={@page <= 1}
            class="rounded-lg bg-[#ebe8f6] px-5 py-2 text-purple disabled:opacity-50"
          >
            {gettext("Previous")}
          </button>
          <button
            :for={n <- 1..@pages}
            type="button"
            phx-click="related_page"
            phx-value-page={n}
            aria-current={if n == @page, do: "page"}
            class={[
              "min-w-10 rounded-lg px-3 py-2 font-bold tabular-nums",
              if(n == @page, do: "bg-purple text-white", else: "bg-[#ebe8f6] text-purple")
            ]}
          >
            {n}
          </button>
          <button
            type="button"
            phx-click="related_page"
            phx-value-page={@page + 1}
            disabled={@page >= @pages}
            class="rounded-lg bg-[#ebe8f6] px-5 py-2 text-purple disabled:opacity-50"
          >
            {gettext("Next")}
          </button>
        </div>
      </nav>
    </section>
    """
  end

  defp relation_label(:all), do: gettext("All")
  defp relation_label(type), do: Dictionary.SignRelation.relation_to_string(type)

  # "APPLE (B)" -> "Apple (B)", as in the design
  defp related_title(sign) do
    (sign.id_gloss_annotation || sign.id_gloss)
    |> String.downcase()
    |> then(
      &Regex.replace(~r/(^|[\s(\-\/])(\p{L})/u, &1, fn _, pre, letter ->
        pre <> String.upcase(letter)
      end)
    )
  end

  defp search_results(assigns) do
    search_term = Map.get(assigns.query_params, "q")
    handshape = Map.get(assigns.query_params, "hs")
    location = Map.get(assigns.query_params, "loc")

    # Check if current sign's keywords contain the search term
    current_sign_has_search_term =
      search_term && assigns[:sign] &&
        Enum.any?(assigns.sign.keywords, fn %{text: keyword} ->
          String.downcase(keyword) == String.downcase(search_term)
        end)

    # Find the first sign in search results that has the search term in its keywords
    first_matching_sign =
      if search_term && assigns[:search_results] && not current_sign_has_search_term do
        Enum.find(assigns.search_results, fn id_gloss ->
          case Dictionary.get_sign_by_id_gloss(id_gloss, assigns.current_scope) do
            %Dictionary.Sign{keywords: keywords} ->
              Enum.any?(keywords, fn %{text: keyword} ->
                String.downcase(keyword) == String.downcase(search_term)
              end)

            _ ->
              false
          end
        end)
      end

    assigns =
      assign(assigns,
        search_term: search_term,
        handshape: handshape,
        location: location,
        current_sign_has_search_term: current_sign_has_search_term,
        first_matching_sign: first_matching_sign,
        match_count: Enum.count(assigns[:search_results] || [])
      )

    ~H"""
    <div class="flex flex-row items-center">
      <!-- Go back to matches button when current sign doesn't contain the search term -->
      <div
        :if={@search_term && @first_matching_sign && not @current_sign_has_search_term}
      >
        <.link
          class="inline-flex items-center gap-2 rounded-lg border-2 border-purple px-4 py-2 font-bold text-purple hover:bg-purple/5"
          href={~p"/dictionary/sign/#{@first_matching_sign}?#{@query_params}"}
        >
          ← Go back to matches for <i>"{@search_term}"</i>
        </.link>
      </div>

    <!-- Show normal matches when current sign contains the search term or no specific match to go back to -->
      <div
        :if={
          assigns[:search_results] && not Enum.empty?(@search_results) &&
            (@current_sign_has_search_term || is_nil(@first_matching_sign) || is_nil(@search_term))
        }
        class="flex flex-wrap items-center gap-3"
      >
        <div id="matches-label" class="whitespace-nowrap text-base-content/70" phx-no-format>
          {ngettext("%{count} sign matches", "%{count} signs match", @match_count)}<span :if={assigns[:search_term]}> <strong class="text-base-content">"{@search_term}"</strong></span><span :if={
            assigns[:handshape]
          }> a {@handshape} handshape</span><span :if={assigns[:location]}> at {@location} location</span>
        </div>
        <nav class="flex items-center gap-2" aria-labelledby="matches-label">
          <% len = Enum.count(@search_results) %>
          <% current_for_index =
            if @sign && @sign.type == :variant && @sign.citation do
              @sign.citation.id_gloss
            else
              @current
            end %>
          <% cur_i = (Enum.find_index(@search_results, &(&1 == current_for_index)) || 0) + 1 %>
          <% lower_bound = min(cur_i - 2, len - 4) %>
          <% upper_bound = max(cur_i + 2, 5) %>
          <.search_result
            id_gloss={Enum.at(@search_results, 0)}
            query_params={@query_params}
            selected={cur_i}
            index={1}
          />
          <span
            aria-hidden="true"
            class={[
              "px-1 font-bold text-purple",
              if(lower_bound <= 2, do: "hidden")
            ]}
          >
            &hellip;
          </span>
          <%= for i <- lower_bound..upper_bound do %>
            <.search_result
              :if={1 < i and i < len}
              id_gloss={@search_results |> Enum.at(i - 1)}
              query_params={@query_params}
              selected={cur_i}
              index={i}
            />
          <% end %>
          <span
            aria-hidden="true"
            class={[
              "px-1 font-bold text-purple",
              if(upper_bound >= len - 1, do: "hidden")
            ]}
          >
            &hellip;
          </span>
          <.search_result
            :if={len > 1}
            id_gloss={Enum.at(@search_results, len - 1)}
            query_params={@query_params}
            selected={cur_i}
            index={len}
          />
        </nav>
      </div>
    </div>
    """
  end

  defp search_result(assigns) do
    ~H"""
    <a
      id={"search_result_#{@id_gloss}"}
      class={[
        "grid h-10 min-w-10 place-items-center rounded-lg border-2 border-purple px-2 font-bold tabular-nums",
        if(@index == @selected, do: "bg-purple text-white", else: "text-purple hover:bg-purple/5")
      ]}
      href={~p"/dictionary/sign/#{@id_gloss}?#{@query_params}"}
      aria-current={if @index == @selected, do: "page"}
      aria-label={gettext("Match %{n}", n: @index)}
    >
      {@index}
    </a>
    """
  end

  # Renders a single clickable page-number link for the pagination control
  defp page_link(assigns) do
    ~H"""
    <.link
      id={"page_link_#{@page_number}"}
      class={"join-item border-none btn #{if @page_number == @current_page do "bg-slate-300" end}"}
      patch={~p"/dictionary/sign?#{Map.put(@query_params, "page", @page_number)}"}
    >
      {@page_number}
    </.link>
    """
  end

  # Renders the pagination controls
  defp pagination(assigns) do
    ~H"""
    <div :if={@total_pages > 1} class="input join gap-0 w-min p-0 border-none mt-4">
      <% lower_bound = min(@page - 2, @total_pages - 4) %>
      <% upper_bound = max(@page + 2, 5) %>
      <.page_link page_number={1} query_params={@query_params} current_page={@page} />
      <span class={["join-item border-none btn btn-disabled", if(lower_bound <= 2, do: "hidden")]}>
        &hellip;
      </span>
      <%= for i <- lower_bound..upper_bound do %>
        <.page_link
          :if={1 < i and i < @total_pages}
          page_number={i}
          query_params={@query_params}
          current_page={@page}
        />
      <% end %>
      <span class={["join-item border-none btn btn-disabled", if(upper_bound >= @total_pages - 1, do: "hidden")]}>
        &hellip;
      </span>
      <.page_link
        :if={@total_pages > 1}
        page_number={@total_pages}
        query_params={@query_params}
        current_page={@page}
      />
    </div>
    """
  end

  # Sorts keyword matches alphabetically and slices out the requested page.
  defp paginate_matches(inexact_matches, page, per_page) do
    sorted = Enum.sort_by(inexact_matches, fn {kw, _, _} -> String.downcase(kw) end)
    total = Enum.count(sorted)
    total_pages = max(ceil(total / per_page), 1)
    page = min(page, total_pages)
    paged = Enum.slice(sorted, (page - 1) * per_page, per_page)
    %{entries: paged, page: page, total_pages: total_pages, total_matches: total}
  end
end
