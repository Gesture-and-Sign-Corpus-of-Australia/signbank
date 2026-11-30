defmodule VideoScroller do
  @moduledoc """
  Shows a sign and its variants in a carosel.
  """
  use SignbankWeb, :live_component
  import SignbankWeb.MapComponents

  def render(assigns) do
    # if we're on a citation sign, concat it into list with all variants,
    # if we're on a variant then travel up to the headsign and do that
    citation_sign =
      if assigns.sign.type == :citation do
        assigns.sign
      else
        assigns.sign.citation
      end

    citation_and_variants =
      [citation_sign]
      |> Enum.concat(citation_sign.variants)
      |> Enum.sort_by(& &1.id_gloss)

    index_of_current_sign =
      Enum.find_index(citation_and_variants, &(&1.id_gloss == assigns.sign.id_gloss))

    query_params = assigns[:query_params] || %{}

    assigns =
      assign(
        assigns,
        index_of_current_sign: index_of_current_sign,
        citation_and_variants: citation_and_variants,
        next_sign_link:
          if index_of_current_sign > 0 do
            case Enum.fetch(citation_and_variants, index_of_current_sign - 1) do
              {:ok, s} -> ~p"/dictionary/sign/#{s.id_gloss}?#{query_params}"
              :error -> nil
            end
          else
            nil
          end,
        previous_sign_link:
          case Enum.fetch(citation_and_variants, index_of_current_sign + 1) do
            {:ok, s} -> ~p"/dictionary/sign/#{s.id_gloss}?#{query_params}"
            :error -> nil
          end
      )

    ~H"""
    <div class="entry-page__videos_scroller">
      <.video_frame id={"variant_video_#{@sign.id}_#{@counter}"} sign={@sign} />
      <nav
        :if={@next_sign_link || @previous_sign_link}
        class="grid grid-cols-[1fr_auto_1fr] items-center gap-2 border-b border-base-300 py-3 mt-2"
        aria-label={gettext("Variants of this sign")}
      >
        <.variant_link id="previous_variant" to={@next_sign_link} direction={:previous} />
        <span class="font-bold tabular-nums">
          {gettext("%{n} of %{count} variants",
            n: @index_of_current_sign + 1,
            count: Enum.count(@citation_and_variants)
          )}
        </span>
        <.variant_link id="next_variant" to={@previous_sign_link} direction={:next} />
      </nav>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :to, :string, default: nil
  attr :direction, :atom, values: [:previous, :next]

  defp variant_link(assigns) do
    ~H"""
    <%= if @to do %>
      <.link
        id={@id}
        patch={@to}
        class={[
          "inline-flex items-center gap-2 rounded-md px-1 hover:underline",
          if(@direction == :next, do: "justify-self-end")
        ]}
      >
        <.variant_link_label direction={@direction} />
      </.link>
    <% else %>
      <span
        id={@id}
        aria-disabled="true"
        class={[
          "inline-flex items-center gap-2 px-1 text-base-content/40",
          if(@direction == :next, do: "justify-self-end")
        ]}
      >
        <.variant_link_label direction={@direction} />
      </span>
    <% end %>
    """
  end

  defp variant_link_label(%{direction: :previous} = assigns) do
    ~H"""
    <.icon name="hero-arrow-left" class="size-4" />
    <span>{gettext("previous")}<span class="sr-only"> {gettext("variant")}</span></span>
    """
  end

  defp variant_link_label(%{direction: :next} = assigns) do
    ~H"""
    <span>{gettext("next")}<span class="sr-only"> {gettext("variant")}</span></span>
    <.icon name="hero-arrow-right" class="size-4" />
    """
  end

  defp video_frame_class(sign) do
    if sign.english_entry do
      "english_entry"
    else
      if sign.is_signed_english_only do
        "se_only"
      else
        Atom.to_string(sign.type)
      end
    end
  end

  defp video_frame(assigns) do
    # TODO: refactor along with linguistic_view.html.heex
    ~H"""
    <div id={"video_#{@id}"} class={["video-frame", video_frame_class(@sign)]}>
      <div class="video-frame__video_wrapper">
        <%= if @sign.active_video do %>
          <video controls muted autoplay width="600">
            <source
              :if={@sign.active_video}
              src={"#{Application.fetch_env!(:signbank, :media_url)}/#{@sign.active_video.url}"}
            />
          </video>
        <% else %>
          <p class="w-full aspect-video rounded-sm bg-base-300 flex items-center justify-center">
            {gettext("This entry has no video")}
          </p>
        <% end %>
        <div class="video-frame__sign-type">
          {cond do
            @sign.english_entry -> "fingerspelled"
            @sign.is_signed_english_only -> "Signed English-only"
            @sign.type == :citation -> "citation"
            @sign.type == :variant -> "variant"
          end}
        </div>
        <.australia_map selected={@sign.regions} />
      </div>
    </div>
    """
  end
end
