defmodule Deadlol.Catalog.TextTest do
  use ExUnit.Case, async: true

  alias Deadlol.Catalog.Text
  doctest Text

  test "strips inline svg, tags and entities" do
    html =
      ~s(Charges up <svg width="128"\n viewBox="0 0 1 1"><path d="M1"/></svg>\n<span class="x">bonus</span> &amp; more<br><br>Second &#39;line&#39;)

    assert Text.strip_html(html) == "Charges up bonus & more\nSecond 'line'"
  end

  test "handles Data Dragon markup" do
    html =
      "<mainText><stats><attention>60</attention> de Poder<br><attention>300</attention> de Vida</stats><br><br><passive>Tormento</passive></mainText>"

    assert Text.strip_html(html) == "60 de Poder\n300 de Vida\nTormento"
  end

  test "nil becomes empty string" do
    assert Text.strip_html(nil) == ""
  end
end
