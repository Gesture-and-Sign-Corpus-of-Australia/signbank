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
    category = blank_to_nil(Map.get(params, "cat"))

    # Logged-in users always see crude signs; anonymous users default to hidden until client preference arrives
    allow_crude_signs = if socket.assigns[:current_scope], do: true, else: false

    socket =
      assign(socket,
        error: nil,
        inexact_matches: [],
        category_signs: [],
        query_params: persist_query_params(params),
        search_term: search_term,
        handshape: handshape,
        location: location,
        category: category,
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

        # Category only (no keyword): the results are every sign in that category
        category && blank?(search_term) ->
          socket =
            assign(socket,
              search_results:
                Dictionary.get_signs_by_semantic_category(
                  category,
                  socket.assigns.current_scope,
                  socket.assigns.allow_crude_signs
                )
            )

          if id_gloss do
            assign(socket, sign: load_sign(id_gloss, socket.assigns.current_scope))
          else
            socket
          end

        # If we don't have an ID gloss, then we want to disambiguate `q`
        id_gloss ->
          socket =
            if search_term do
              case keyword_search(
                     search_term,
                     socket.assigns.current_scope,
                     socket.assigns.allow_crude_signs,
                     category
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
                 socket.assigns.allow_crude_signs,
                 category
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
      ~H"""
      <Layouts.app flash={@flash} current_scope={@current_scope}>
        <div
          id="crude-preference-handler"
          phx-hook="CrudePreferenceHandler"
          data-logged-in={@current_scope != nil}
        >
        </div>
        <nav class="flex flex-col w-full md:w-unset md:flex-row justify-between mt-4">
          <div class="flex flex-col w-full md:w-unset md:flex-row gap-4 self-end">
            <.entry_nav sign={@sign} current_scope={@current_scope} />
            <div :if={!@sign.published} class="bg-striped p-2">This entry is not published.</div>
          </div>
          <.search_results
            current={@sign.id_gloss}
            search_results={assigns[:search_results]}
            query_params={@query_params}
            sign={@sign}
            current_scope={@current_scope}
          />
        </nav>

        <%!-- TODO: move onto video --%>
        <div :if={@sign.sense_number} class="level">
          <p :if={@sign.sense_number == 1}>
            {gettext(
              "This sign has two or more completely separate meanings. Click Next to see the other ones."
            )}
          </p>
          <p :if={@sign.sense_number > 1}>
            {gettext(
              "This sign has two or more completely separate meanings. Click Next and Previous to see the other ones."
            )}
          </p>
        </div>
        <div class="flex gap-4 flex-col md:flex-row">
          <div class="w-full md:w-[60vw] max-w-[450px] grow-0 shrink-0">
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
            <div :if={Enum.count(@sign.suggested_signs) > 0} style="margin-top: 0.5em">
              <h2>Suggested signs</h2>
              <ul class="flex gap-2">
                <li :for={suggestion <- Enum.sort_by(@sign.suggested_signs, & &1.url)}>
                  <.modal id={"suggesed_sign_modal_#{suggestion.id}"}>
                    <video controls autoplay muted class="w-full md:mx-auto md:mt-8 md:w-4/5">
                      <source src={"#{Application.fetch_env!(:signbank, :media_url)}/#{suggestion.url}"} />
                    </video>
                    <p :if={suggestion.description} class="mt-2">
                      {suggestion.description}
                    </p>
                  </.modal>
                  <%!-- with preload="metadata" this functions as a thumbnail, although its not ideal --%>
                  <%!-- phx-click={show_modal("suggesed_sign_modal_#{suggestion.id}")} --%>
                  <video
                    onclick={"suggesed_sign_modal_#{suggestion.id}.showModal()"}
                    preload="metadata"
                    muted
                    width="100"
                  >
                    <source src={"#{Application.fetch_env!(:signbank, :media_url)}/#{suggestion.url}"} />
                  </video>
                </li>
              </ul>
            </div>
          </div>
          <div>
            <.definitions type={:basic} sign={@sign} />
          </div>
        </div>

        <div>
          <%!-- TODO: add seealso/ant collapsible embeds here --%>
        </div>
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
        <%= if @error && @category do %>
          <div class="space-y-2">
            <p :if={blank?(@search_term)}>
              {gettext("There are no signs in the category “%{category}”.", category: @category)}
            </p>
            <p :if={!blank?(@search_term)}>
              {gettext("No signs in the category “%{category}” match “%{keyword}”.",
                category: @category,
                keyword: @search_term
              )}
            </p>
            <p>
              <.link href={~p"/dictionary/sign?#{%{"cat" => @category}}"} class="underline">
                {gettext("See all signs in “%{category}”", category: @category)}
              </.link>
            </p>
          </div>
        <% end %>
        <%= if @error && !@category do %>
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
        <% end %>
        <%= if !@error do %>
          <%= if @total_matches > 0  and @search_term != nil and @search_term != "" do %>
            <div>
              {@total_matches} close matches found<span :if={@category}> in the category <i>{@category}</i></span>
              <hr />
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
          <%= if @category && blank?(@search_term) && @category_signs != [] do %>
            <section aria-labelledby="category-signs-heading">
              <h2 id="category-signs-heading">
                {ngettext(
                  "1 sign in the category %{category}",
                  "%{count} signs in the category %{category}",
                  @total_matches,
                  category: @category
                )}
              </h2>
              <hr />
              <ul class="keyword-disambig columns-[10rem] gap-x-8 gap-y-1">
                <li
                  :for={sign <- @category_signs}
                  class={[
                    if(!sign.published, do: "after:content-['*'] after:font-xl after:ml-[-0.2em]")
                  ]}
                >
                  <.link
                    class="hover:underline"
                    navigate={~p"/dictionary/sign/#{sign.id_gloss}?#{%{"cat" => @category}}"}
                  >
                    {category_sign_label(sign)}
                  </.link>
                </li>
              </ul>
              <.pagination page={@page} total_pages={@total_pages} query_params={@query_params} />
            </section>
          <% end %>
        <% end %>
      </Layouts.app>
      """
    end
  end

  @impl true
  def handle_params(%{"id" => id_gloss} = params, _url, socket) do
    {:noreply,
     assign(
       socket,
       sign: load_sign(id_gloss, socket.assigns.current_scope)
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
    category = blank_to_nil(Map.get(params, "cat"))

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
          category: category,
          query_params: persist_query_params(params),
          page: page
        )

      if category && blank?(search_term) do
        # Category only: list every sign in the category so the user can pick one.
        {:noreply, assign_category_signs(socket, socket.assigns.allow_crude_signs, page)}
      else
        keyword_search_results(socket, search_term, category, page)
      end
    end
  end

  defp keyword_search_results(socket, search_term, category, page) do
    # TODO: we need to use `n` to get to a specific match number, but right now we can't
    # see other matches and they're not sorted properly anyway
    case Dictionary.fuzzy_find_keyword(
           search_term,
           socket.assigns.current_scope,
           socket.assigns.allow_crude_signs,
           category
         ) do
      # if we match a keyword exactly, and its the only match, jump straight to results
      [{^search_term, matches, _all_published}] ->
        socket = assign(socket, sign: Enum.at(matches, 0))

        # TODO: figure out how to make this not redirect
        {:noreply,
         push_patch(socket,
           to:
             ~p"/dictionary/sign/#{Enum.at(matches, 0)}?#{Map.take(socket.assigns.query_params, ["q", "cat"])}"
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

  @impl true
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
      cond do
        !blank?(socket.assigns.search_term) ->
          rerun_keyword_search(socket, allow)

        socket.assigns.category && socket.assigns[:sign] ->
          assign(socket,
            search_results:
              Dictionary.get_signs_by_semantic_category(
                socket.assigns.category,
                socket.assigns.current_scope,
                allow
              )
          )

        socket.assigns.category ->
          assign_category_signs(socket, allow, socket.assigns.page)

        true ->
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

  # Loads one page of the signs in the selected semantic category for the list view.
  defp assign_category_signs(socket, allow_crude_signs, page) do
    case Dictionary.list_signs_in_semantic_category(
           socket.assigns.category,
           socket.assigns.current_scope,
           allow_crude_signs
         ) do
      [] ->
        assign(socket, error: gettext("No signs in this category."), category_signs: [])

      signs ->
        total = Enum.count(signs)
        total_pages = max(ceil(total / @per_page), 1)
        page = page |> max(1) |> min(total_pages)

        assign(socket,
          error: nil,
          category_signs: Enum.slice(signs, (page - 1) * @per_page, @per_page),
          page: page,
          total_pages: total_pages,
          total_matches: total
        )
    end
  end

  defp rerun_keyword_search(socket, allow) do
    case keyword_search(
           socket.assigns.search_term,
           socket.assigns.current_scope,
           allow,
           socket.assigns.category
         ) do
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
    end
  end

  def keyword_search(search_term, current_scope, allow_crude_signs \\ false, category \\ nil) do
    case Dictionary.fuzzy_find_keyword(search_term, current_scope, allow_crude_signs, category) do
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

  def persist_query_params(params) do
    Map.filter(params, fn {key, val} ->
      key in ["hs", "loc", "q", "cat", "page"] and val not in ["", nil]
    end)
  end

  defp blank?(value), do: value in [nil, ""] or (is_binary(value) and String.trim(value) == "")

  defp blank_to_nil(value), do: if(blank?(value), do: nil, else: value)

  # Shows a sign's keywords in the category list; falls back to its ID gloss
  # if it has no keywords.
  defp category_sign_label(%{keywords: [], id_gloss: id_gloss}), do: id_gloss
  defp category_sign_label(%{keywords: keywords}), do: Enum.join(keywords, ", ")

  # TODO: fix the page title
  defp page_title(:show), do: gettext("Show sign")
  defp page_title(:edit), do: gettext("Edit sign")

  defp keywords(assigns) do
    ~H"""
    <p>
      <strong>Keywords:</strong>
      <%= case @sign.keywords do %>
        <% [] -> %>
          <em>this entry has no keywords</em>
        <% keywords -> %>
          <%= for {%{text: keyword}, index} <- Enum.with_index(keywords, 1) do %>
            <span class={if keyword == @search_term, do: "font-bold"}>{keyword}</span><span :if={
              index < Enum.count(keywords)
            }>, </span>
          <% end %>
      <% end %>
    </p>
    """
  end

  defp search_results(assigns) do
    search_term = Map.get(assigns.query_params, "q")
    handshape = Map.get(assigns.query_params, "hs")
    location = Map.get(assigns.query_params, "loc")
    category = Map.get(assigns.query_params, "cat")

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
        category: category,
        current_sign_has_search_term: current_sign_has_search_term,
        first_matching_sign: first_matching_sign
      )

    ~H"""
    <div class="border-none flex flex-row justify-self-end justify-end items-center text-right">
      <!-- Back to the list of signs when browsing a semantic category -->
      <div :if={@category && is_nil(@search_term)} class="mr-2 md:mr-unset">
        <.link
          class="btn btn-secondary border whitespace-nowrap"
          navigate={~p"/dictionary/sign?#{%{"cat" => @category}}"}
        >
          <span>← All signs in <i>{@category}</i></span>
        </.link>
      </div>
      <!-- Go back to matches button when current sign doesn't contain the search term -->
      <div
        :if={@search_term && @first_matching_sign && not @current_sign_has_search_term}
        class="mr-2 md:mr-unset"
      >
        <.link
          class="btn btn-secondary py-7 border"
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
        class="mr-2 md:mr-unset"
      >
        <div phx-no-format>
          Matches
          <span :if={assigns[:search_term]}>for the word <i>{@search_term}</i></span><span :if={
            assigns[:handshape]
          }>with a {@handshape} handshape</span><span :if={assigns[:location]}> at {@location} location</span><span :if={
            assigns[:category]
          }> in the category <i>{@category}</i></span><%!--
          --%>:
        </div>
        <div class="input join gap-0 w-min p-0 border-none">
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
          <span class={[
            "join-item border-none btn btn-disabled",
            if(lower_bound <= 2, do: "hidden")
          ]}>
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
          <span class={[
            "join-item border-none btn btn-disabled",
            if(upper_bound >= len - 1, do: "hidden")
          ]}>
            &hellip;
          </span>
          <.search_result
            :if={len > 1}
            id_gloss={Enum.at(@search_results, len - 1)}
            query_params={@query_params}
            selected={cur_i}
            index={len}
          />
        </div>
      </div>
    </div>
    """
  end

  defp search_result(assigns) do
    ~H"""
    <a
      id={"search_result_#{@id_gloss}"}
      class={"join-item border-none btn #{if @index == @selected do "bg-slate-300" end}"}
      href={~p"/dictionary/sign/#{@id_gloss}?#{@query_params}"}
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
