defmodule Signbank.CorpusTest do
  use ExUnit.Case, async: true

  alias Signbank.Corpus

  doctest Signbank.Corpus

  describe "normalize_gloss/1" do
    test "strips ELAN notation" do
      assert Corpus.normalize_gloss("SAME+") == "SAME"
      assert Corpus.normalize_gloss("SAME++") == "SAME"
      assert Corpus.normalize_gloss("TASTE(FALSE START)") == "TASTE"
      assert Corpus.normalize_gloss("FALSE START:TASTE") == "TASTE"
      assert Corpus.normalize_gloss(" WAKE ") == "WAKE"
    end

    test "keeps glosses that have no notation to strip" do
      for gloss <- ["WAKE", "PRO1", "FS:T-E-A"] do
        assert Corpus.normalize_gloss(gloss) == gloss
      end
    end

    test "returns an empty string when there is no gloss left" do
      assert Corpus.normalize_gloss("(FALSE START)") == ""
      assert Corpus.normalize_gloss(nil) == ""
    end
  end
end
