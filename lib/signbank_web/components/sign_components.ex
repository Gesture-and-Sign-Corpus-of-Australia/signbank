defmodule SignbankWeb.SignComponents do
  @moduledoc """
  Components for displaying information about a sign.
  """
  use Phoenix.Component
  use Gettext, backend: Signbank.Gettext
  use Phoenix.VerifiedRoutes, endpoint: SignbankWeb.Endpoint, router: SignbankWeb.Router

  alias Phoenix.LiveView.JS
  alias Signbank.Accounts
  alias Signbank.Dictionary

  @role_order [
    :auslan,
    :general,
    :noun,
    :verb,
    :modifier,
    :pointing_sign,
    :interactive,
    :question
  ]

  defp group_definitions_by_role(definitions) do
    definitions
    |> Enum.group_by(fn def -> def.role end)
    |> Enum.to_list()
    |> Enum.sort_by(fn {role, _defs} ->
      Enum.find_index(
        @role_order,
        &(&1 == role)
      )
    end)
  end

  def definition_role_to_string(:general), do: gettext("General Definition")
  def definition_role_to_string(:auslan), do: gettext("Definition in Auslan")
  def definition_role_to_string(:noun), do: gettext("As a Noun")
  def definition_role_to_string(:verb), do: gettext("As a Verb or Adjective")
  def definition_role_to_string(:modifier), do: gettext("As Modifier")

  def definition_role_to_string(:pointing_sign),
    do: gettext("As a Pointing Sign")

  def definition_role_to_string(:question), do: gettext("As a question")
  def definition_role_to_string(:interactive), do: gettext("Interactive")

  attr :type, :atom, values: [:basic, :linguistic], required: true
  attr :sign, Dictionary.Sign, required: true
  attr :user, Accounts.User, required: false

  def definitions(assigns) do
    assigns =
      assign(assigns, :def_groups, definition_groups(assigns.sign, assigns[:user]))

    ~H"""
    <div class="definitions flex flex-col gap-4">
      <div
        :for={{role, group} <- @def_groups}
        class="definition rounded-box bg-white border border-base-300 px-5 py-4"
      >
        <div role="heading" aria-level="2" class="font-bold flex items-center gap-2 text-lg mb-2">
          {definition_role_to_string(role)}
        </div>
        <ol class="definition__senses list-decimal space-y-2 pl-6 leading-relaxed">
          <li :for={definition <- group} class="pl-1 only:list-none only:pl-0">
            <div class="flex gap-2 items-start">
              <SignbankWeb.CoreComponents.icon
                :if={not definition.published}
                name="hero-eye-slash"
                class="size-5 shrink-0 mt-0.5"
              />
              <span :if={not definition.published} class="sr-only">{gettext("Unpublished:")}</span>
              <div>
                {Phoenix.HTML.raw(bold_english_keyword(definition.text))}
              </div>
            </div>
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
          </li>
        </ol>
      </div>
    </div>
    """
  end

  @doc """
  Notes about a sign (augmented meaning, notes, editor notes, ...).

  Unpublished notes and non-public note types
  are only shown to users who can see unpublished content.
  """
  attr :sign, Dictionary.Sign, required: true
  attr :user, Accounts.User, required: false

  def notes(assigns) do
    assigns = assign(assigns, :note_groups, note_groups(assigns.sign, assigns[:user]))

    ~H"""
    <div :if={@note_groups != []} class="notes flex flex-col gap-4">
      <section :for={{type, group} <- @note_groups} class="bg-white-200 shadow-sm p-4">
        <h3 class="text-lg">
          {Dictionary.Note.type_to_string(type)}
        </h3>
        <div :for={note <- group} class="flex gap-2">
          <SignbankWeb.CoreComponents.icon
            :if={not note.published}
            name="hero-eye-slash"
            class="size-6"
          />
          <p>{note.text}</p>
        </div>
      </section>
    </div>
    """
  end

  @doc """
  The notes of `sign` that `user` may see, grouped by type in display order,
  as `[{type, [%Note{}]}]`. Unpublished notes and non-public note types are
  only included for users who can see unpublished content.
  """
  def note_groups(sign, user \\ nil) do
    can_see_unpublished? = Accounts.can_see_unpublished?(user)

    sign.notes
    |> Enum.filter(fn note ->
      can_see_unpublished? or
        (note.published and note.type in Dictionary.Note.public_types())
    end)
    |> Enum.group_by(& &1.type)
    |> Enum.sort_by(fn {type, _notes} ->
      Enum.find_index(Dictionary.Note.types(), &(&1 == type))
    end)
  end

  defp bold_english_keyword(nil) do
    nil
  end

  defp bold_english_keyword(text) do
    [definition | rest] =
      Regex.split(
        ~r/.(\s\w+)? English =(\w*?)(.|$)/,
        text,
        include_captures: true,
        on: :all
      )

    bolded =
      rest
      |> Enum.chunk_every(2)
      |> Enum.map(fn [english_equals, keywords] ->
        english_equals <>
          Regex.replace(
            ~r/(\([^,;.]*\)\s?)?([-\w'‘’“”!? ]+)(?<bracketed>.? ?\[.*\] ?)?(\s?\([^,;.]*\))?(?=[,;.]|$){1}/,
            keywords,
            "\\1<b>\\2</b>\\3\\4"
          )
      end)

    Enum.join([
      definition,
      bolded
    ])
  end

  @doc """
  The definitions of `sign` that `user` may see, grouped by role in display order,
  as `[{role, [%Definition{}]}]`. Variants also show their citation's definitions.
  """
  def definition_groups(sign, user \\ nil) do
    filter_unpublished = fn def ->
      if Accounts.can_see_unpublished?(user), do: true, else: def.published
    end

    # to prevent new roles defaulting to being shown
    filter_unknown_roles = fn {role, _defs} -> role in @role_order end

    sign.definitions
    |> Enum.concat(
      case sign do
        # Variants show their citation entry's definitions
        %Dictionary.Sign{citation: %Dictionary.Sign{definitions: definitions}} -> definitions
        _ -> []
      end
    )
    |> Enum.filter(filter_unpublished)
    |> group_definitions_by_role()
    |> Enum.filter(filter_unknown_roles)
  end

  @doc """
  Splits a definition into its sense text and its trailing English equivalents,
  e.g. `"A round fruit. English = apple."` -> `{"A round fruit.", "English: <b>apple</b>"}`.
  The equivalents come back as HTML with the keywords bolded, or `nil` if the
  text has none.
  """
  def split_english(nil), do: {nil, nil}

  def split_english(text) do
    case Regex.run(~r/^(.*?[.!?)])\s+((?:\w+\s)?English =.*)$/su, text) do
      [_, sense, english] ->
        html =
          bold_english_keyword(". " <> english)
          |> String.replace_prefix(".", "")
          |> String.replace(" English =", " English:")
          |> String.trim()
          |> String.replace(~r/\.$/, "")

        {sense, html}

      _ ->
        {text, nil}
    end
  end

  attr :class, :string, required: false
  attr :sign, Dictionary.Sign, required: false

  attr :view, :atom,
    values: [:basic, :detail, :edit],
    default: :basic,
    doc: "used to stay in the same view on navigation"

  attr :current_scope, Scope, required: false

  attr :show_view_link, :boolean,
    default: true,
    doc: "render the basic/detailed view switch before the nav; set false to place `view_link/1` yourself"

  def entry_nav(assigns) do
    %{previous: previous, position: position, next: next} =
      Dictionary.get_prev_next_signs!(assigns.sign, Map.get(assigns, :current_scope))

    to_url = fn
      nil ->
        nil

      %Dictionary.Sign{id_gloss: id_gloss} ->
        case assigns.view do
          :basic ->
            ~p"/dictionary/sign/#{id_gloss}"

          :detail ->
            ~p"/dictionary/sign/#{id_gloss}/detail"

          :edit ->
            ~p"/dictionary/sign/#{id_gloss}/edit"
        end
    end

    assigns =
      assign(
        assigns,
        next: to_url.(next),
        previous: to_url.(previous),
        position: format_count(position),
        sign_count: format_count(Dictionary.count_signs(Map.get(assigns, :current_scope)))
      )

    ~H"""
    <div class="flex flex-wrap items-center gap-3">
      <.view_link :if={@show_view_link} sign={@sign} view={@view} />
      <nav
        class="inline-flex items-center gap-1 rounded-xl bg-[#ebe8f6] p-1"
        aria-label={gettext("Browse all signs")}
      >
        <.link
          :if={@previous}
          id={"search_result_#{@sign.id_gloss}_prev"}
          class="inline-flex items-center gap-2 rounded-lg border border-purple/15 bg-white px-3 py-1.5 font-bold text-purple hover:bg-purple/5"
          patch={@previous}
          phx-click={JS.push_focus()}
        >
          <SignbankWeb.CoreComponents.icon name="hero-arrow-left" class="size-4" />
          <span>{gettext("Previous")}<span class="hidden sm:inline"> {gettext("sign")}</span></span>
        </.link>
        <span
          :if={!@previous}
          aria-disabled="true"
          class="inline-flex items-center gap-2 rounded-lg px-3 py-1.5 font-bold text-purple/40"
        >
          <SignbankWeb.CoreComponents.icon name="hero-arrow-left" class="size-4" />
          <span>{gettext("Previous")}<span class="hidden sm:inline"> {gettext("sign")}</span></span>
        </span>
        <span class="px-2 text-sm text-base-content/70 tabular-nums whitespace-nowrap">
          {gettext("%{position} of %{count}", position: @position, count: @sign_count)}
        </span>
        <.link
          :if={@next}
          id={"search_result_#{@sign.id_gloss}_next"}
          class="inline-flex items-center gap-2 rounded-lg bg-purple px-3 py-1.5 font-bold text-white hover:bg-purple/90"
          patch={@next}
          phx-click={JS.push_focus()}
        >
          <span>{gettext("Next")}<span class="hidden sm:inline"> {gettext("sign")}</span></span>
          <SignbankWeb.CoreComponents.icon name="hero-arrow-right" class="size-4" />
        </.link>
        <span
          :if={!@next}
          aria-disabled="true"
          class="inline-flex items-center gap-2 rounded-lg px-3 py-1.5 font-bold text-purple/40"
        >
          <span>{gettext("Next")}<span class="hidden sm:inline"> {gettext("sign")}</span></span>
          <SignbankWeb.CoreComponents.icon name="hero-arrow-right" class="size-4" />
        </span>
      </nav>
    </div>
    """
  end

  attr :sign, Dictionary.Sign, required: true
  attr :view, :atom, values: [:basic, :detail, :edit], default: :basic
  attr :class, :any, default: nil

  @doc "Link switching between the basic and detailed views of a sign."
  def view_link(assigns) do
    ~H"""
    <.link
      class={[
        "inline-flex items-center gap-2 rounded-lg border border-[#e0dcf0] bg-[#ebe8f6] px-4 py-2 font-bold text-purple hover:bg-[#e0dcf0]",
        @class
      ]}
      patch={
        if @view == :detail,
          do: ~p"/dictionary/sign/#{@sign.id_gloss}",
          else: ~p"/dictionary/sign/#{@sign.id_gloss}/detail"
      }
    >
      <SignbankWeb.CoreComponents.icon name="hero-arrow-up-right" class="size-5" />
      {if @view == :detail, do: gettext("Basic view"), else: gettext("Detailed view")}
    </.link>
    """
  end

  # 2960 -> "2,960"
  defp format_count(nil), do: nil

  defp format_count(n) when is_integer(n) do
    n
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end

  defp format_count(other), do: other
end
