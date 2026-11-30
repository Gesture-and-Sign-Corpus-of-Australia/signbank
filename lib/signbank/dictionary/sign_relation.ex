defmodule Signbank.Dictionary.SignRelation do
  @moduledoc """
  A relationship between two signs (e.g., antonym)
  """
  use Ecto.Schema
  use Gettext, backend: Signbank.Gettext

  import Ecto.Changeset

  @relation_types [
    :antonym,
    :synonym,
    :see_also
  ]
  def relation_types, do: @relation_types

  def relation_to_string(:antonym), do: gettext("Antonym")
  def relation_to_string(:synonym), do: gettext("Synonym")
  def relation_to_string(:see_also), do: gettext("See also")

  schema "sign_relations" do
    belongs_to :sign_a, Signbank.Dictionary.Sign
    belongs_to :sign_b, Signbank.Dictionary.Sign

    field :type, Ecto.Enum, values: @relation_types

    timestamps type: :utc_datetime
  end

  @doc false
  def changeset(relation, attrs) do
    required_fields = [
      :sign_a_id,
      :sign_b_id,
      :type
    ]

    relation
    |> cast(attrs, required_fields)
    |> validate_required(required_fields)
    |> validate_not_self_relation()
    |> foreign_key_constraint(:sign_a_id)
    |> foreign_key_constraint(:sign_b_id)
    |> unique_constraint(:id, name: "sign_relations_pkey")
  end

  defp validate_not_self_relation(changeset) do
    if get_field(changeset, :sign_a_id) != nil and
         get_field(changeset, :sign_a_id) == get_field(changeset, :sign_b_id) do
      add_error(changeset, :sign_b_id, "a sign cannot be related to itself")
    else
      changeset
    end
  end

  @doc """
  Whether a relation type reads the same in both directions. Synonyms and
  antonyms are symmetric, so a relation stored as A→B is also shown on B's page.
  """
  def symmetric?(type), do: type in [:antonym, :synonym]
end
