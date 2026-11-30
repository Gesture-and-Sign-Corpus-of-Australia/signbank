defmodule Signbank.DictionaryRelationsTest do
  use Signbank.DataCase

  alias Signbank.Dictionary
  alias Signbank.Dictionary.{Sign, SignRelation}

  defp sign_fixture(id_gloss, attrs \\ %{}) do
    Repo.insert!(
      struct(
        %Sign{
          id_gloss: id_gloss,
          id_gloss_annotation: String.upcase(id_gloss),
          type: :citation,
          published: true,
          morphology: %{},
          phonology: %{}
        },
        attrs
      )
    )
  end

  defp relate(a, b, type) do
    %SignRelation{}
    |> SignRelation.changeset(%{sign_a_id: a.id, sign_b_id: b.id, type: type})
    |> Repo.insert!()
  end

  defp glosses(related), do: Enum.map(related, fn {type, s} -> {type, s.id_gloss} end)

  describe "SignRelation.changeset/2" do
    test "requires both signs and a type" do
      changeset = SignRelation.changeset(%SignRelation{}, %{})
      refute changeset.valid?
      assert %{sign_a_id: _, sign_b_id: _, type: _} = errors_on(changeset)
    end

    test "rejects relating a sign to itself" do
      sign = sign_fixture("house1a")

      changeset =
        SignRelation.changeset(%SignRelation{}, %{
          sign_a_id: sign.id,
          sign_b_id: sign.id,
          type: :synonym
        })

      assert %{sign_b_id: ["a sign cannot be related to itself"]} = errors_on(changeset)
    end
  end

  describe "list_related_signs/2" do
    test "returns symmetric relations from both sides, see_also only from its owner" do
      house = sign_fixture("house1a")
      home = sign_fixture("home1a")
      building = sign_fixture("building1a")

      relate(house, home, :synonym)
      relate(house, building, :see_also)

      assert glosses(Dictionary.list_related_signs(house)) ==
               [{:synonym, "home1a"}, {:see_also, "building1a"}]

      # synonym is shown on the other sign too; see_also is not
      assert glosses(Dictionary.list_related_signs(home)) == [{:synonym, "house1a"}]
      assert Dictionary.list_related_signs(building) == []
    end

    test "orders synonyms, then antonyms, then see also, and deduplicates pairs stored twice" do
      good = sign_fixture("good1a")
      bad = sign_fixture("bad1a")
      great = sign_fixture("great1a")
      fine = sign_fixture("fine1a")
      nice = sign_fixture("nice1a")

      relate(good, nice, :see_also)
      relate(good, bad, :antonym)
      relate(good, great, :synonym)
      relate(fine, good, :synonym)
      # same pair entered from both ends
      relate(great, good, :synonym)

      assert glosses(Dictionary.list_related_signs(good)) == [
               {:synonym, "fine1a"},
               {:synonym, "great1a"},
               {:antonym, "bad1a"},
               {:see_also, "nice1a"}
             ]
    end

    test "hides unpublished related signs from the public" do
      house = sign_fixture("house1a")
      hidden = sign_fixture("hidden1a", %{published: false})
      relate(house, hidden, :synonym)

      assert Dictionary.list_related_signs(house) == []
      assert Dictionary.list_related_signs(house, %{user: %{role: nil}}) == []

      assert glosses(Dictionary.list_related_signs(house, %{user: %{role: :editor}})) ==
               [{:synonym, "hidden1a"}]
    end
  end
end
