defmodule Deadlol.Catalog.Text do
  @moduledoc "Helpers to turn game HTML (Deadlock tooltips, Data Dragon markup) into plain text."

  @entities %{
    "&nbsp;" => " ",
    "&amp;" => "&",
    "&lt;" => "<",
    "&gt;" => ">",
    "&quot;" => "\"",
    "&#39;" => "'",
    "&apos;" => "'"
  }

  @doc """
  Strips HTML/SVG markup, turning `<br>` into line breaks and collapsing whitespace.

      iex> Deadlol.Catalog.Text.strip_html(~s(Deals <span class="highlight">165</span><br>damage <svg><path/></svg>!))
      "Deals 165\\ndamage !"
  """
  @spec strip_html(String.t() | nil) :: String.t()
  def strip_html(nil), do: ""

  def strip_html(html) when is_binary(html) do
    html
    |> String.replace(~r/\s+/, " ")
    |> String.replace(~r{<svg\b.*?</svg>}is, " ")
    |> String.replace(~r{<br\s*/?>}i, "\n")
    |> String.replace(~r{</(p|div|li|stats|mainText)>}i, "\n")
    |> String.replace(~r{<[^>]*>}, "")
    |> String.replace(~r{&#(\d+);}, fn m ->
      [_, code] = Regex.run(~r{&#(\d+);}, m)
      <<String.to_integer(code)::utf8>>
    end)
    |> String.replace(Map.keys(@entities), &Map.fetch!(@entities, &1))
    |> String.split("\n")
    |> Enum.map(&(&1 |> String.replace(~r/[ \t\r]+/, " ") |> String.trim()))
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
  end
end
