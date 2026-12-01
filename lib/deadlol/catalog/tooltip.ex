defmodule Deadlol.Catalog.Tooltip do
  @moduledoc """
  Builds a game-agnostic item tooltip, stored in the `tooltip` JSON column of
  `deadlock_items` and `lol_items` so the UI never calls a third-party API to show it.

  Shape (string keys, so the value round-trips through the JSON column unchanged):

      %{
        "cooldown" => "14s" | nil,
        "sections" => [
          %{
            "kind" => "stats" | "innate" | "passive" | "active",
            "title" => String.t() | nil,
            "text" => String.t() | nil,
            "stats" => [%{"label" => String.t(), "value" => String.t()}]
          }
        ]
      }
  """

  alias Deadlol.Catalog.Text

  @type t :: %{String.t() => term()}

  @kinds ~w(innate passive active)

  ## Deadlock

  @doc """
  Builds a tooltip from a Deadlock asset item (ideally fetched with `language=brazilian`).

  Uses `tooltip_sections` for structure, `loc_string` for the text and `properties`
  (label, value, prefix, postfix) for the stat lines.
  """
  @spec from_deadlock(map()) :: t()
  def from_deadlock(raw) when is_map(raw) do
    props = if is_map(raw["properties"]), do: raw["properties"], else: %{}

    sections =
      for section <- List.wrap(raw["tooltip_sections"]),
          attr <- List.wrap(section["section_attributes"]),
          section = deadlock_section(section["section_type"], attr, props),
          section != nil,
          do: section

    %{"cooldown" => deadlock_cooldown(props), "sections" => merge_adjacent(sections)}
  end

  defp deadlock_section(type, attr, props) do
    names =
      List.wrap(attr["important_properties"]) ++
        List.wrap(attr["properties"]) ++ List.wrap(attr["elevated_properties"])

    stats =
      names
      |> Enum.uniq()
      # Shown once in the tooltip header instead.
      |> Enum.reject(&(&1 == "AbilityCooldown"))
      |> Enum.flat_map(fn name -> List.wrap(deadlock_stat(props[name])) end)

    text = attr["loc_string"] |> Text.strip_html() |> blank_to_nil()

    if text == nil and stats == [] do
      nil
    else
      %{
        "kind" => if(type in @kinds, do: type, else: "passive"),
        "title" => nil,
        "text" => text,
        "stats" => stats
      }
    end
  end

  # Consecutive attribute groups of the same section type are shown as one block.
  defp merge_adjacent(sections) do
    sections
    |> Enum.chunk_by(& &1["kind"])
    |> Enum.map(fn [first | _] = group ->
      %{
        first
        | "text" => group |> Enum.map(& &1["text"]) |> Enum.reject(&is_nil/1) |> join_or_nil(),
          "stats" => Enum.flat_map(group, & &1["stats"])
      }
    end)
  end

  defp deadlock_stat(%{"value" => value} = prop) do
    label = prop["label"] || prop["postvalue_label"]
    value = value |> to_string() |> String.trim()

    cond do
      not is_binary(label) or label == "" -> nil
      zero?(value) or value == to_string(prop["disable_value"]) -> nil
      true -> %{"label" => label, "value" => format_value(value, prop)}
    end
  end

  defp deadlock_stat(_), do: nil

  defp deadlock_cooldown(props) do
    case props["AbilityCooldown"] do
      %{"value" => value} ->
        value = to_string(value)
        if zero?(value), do: nil, else: trim_number(value) <> "s"

      _ ->
        nil
    end
  end

  defp format_value(value, prop) do
    {number, unit} = split_unit(value)
    sign = if prop["prefix"] == "{s:sign}" and not String.starts_with?(number, "-"), do: "+"
    postfix = prop["postfix"] || unit

    "#{sign}#{trim_number(number)}#{postfix}"
  end

  # Deadlock encodes distances as "3m"; keep the unit when there's no explicit postfix.
  defp split_unit(value) do
    case Regex.run(~r/^(-?[\d.]+)\s*([a-z]*)$/i, value) do
      [_, number, unit] -> {number, unit}
      _ -> {value, ""}
    end
  end

  defp trim_number(value) do
    case Float.parse(value) do
      {float, ""} when float == trunc(float) -> Integer.to_string(trunc(float))
      {float, ""} -> float |> Float.round(2) |> Float.to_string()
      _ -> value
    end
  end

  defp zero?(value) do
    {number, _} = split_unit(value)

    case Float.parse(number) do
      {float, _} -> float == 0.0
      :error -> value == ""
    end
  end

  ## League of Legends

  @doc """
  Builds a tooltip from a Data Dragon item description (`<mainText>` markup):
  `<stats>` lines become stat pairs and each `<passive>`/`<active>` heading starts a section.
  """
  @spec from_lol(String.t() | nil) :: t()
  def from_lol(nil), do: %{"cooldown" => nil, "sections" => []}

  def from_lol(html) when is_binary(html) do
    {stats_html, rest} =
      case Regex.run(~r{<stats>(.*?)</stats>}is, html, return: :index) do
        [{start, len}, {s_start, s_len}] ->
          {binary_part(html, s_start, s_len),
           binary_part(html, 0, start) <>
             binary_part(html, start + len, byte_size(html) - start - len)}

        nil ->
          {"", html}
      end

    stats_section =
      case lol_stats(stats_html) do
        [] -> []
        stats -> [%{"kind" => "stats", "title" => nil, "text" => nil, "stats" => stats}]
      end

    %{"cooldown" => nil, "sections" => stats_section ++ lol_sections(rest)}
  end

  defp lol_stats(html) do
    html
    |> String.split(~r{<br\s*/?>}i)
    |> Enum.flat_map(fn line ->
      value =
        case Regex.run(~r{<attention>(.*?)</attention>}is, line) do
          [_, v] -> Text.strip_html(v)
          nil -> nil
        end

      label =
        line
        |> String.replace(~r{<attention>.*?</attention>}is, "")
        |> Text.strip_html()
        |> String.replace(~r/^de\s+/u, "")

      cond do
        label == "" and value in [nil, ""] -> []
        value in [nil, ""] -> [%{"label" => label, "value" => ""}]
        true -> [%{"label" => label, "value" => value}]
      end
    end)
  end

  defp lol_sections(html) do
    # Split right before each <passive>/<active> heading, keeping the heading in its chunk.
    html
    |> String.split(~r{(?=<(?:passive|active)>)}i)
    |> Enum.flat_map(fn chunk ->
      case Regex.run(~r{^<(passive|active)>(.*?)</\1>(.*)$}is, chunk) do
        [_, kind, title, body] ->
          [
            %{
              "kind" => String.downcase(kind),
              "title" => title |> Text.strip_html() |> blank_to_nil(),
              "text" => body |> Text.strip_html() |> blank_to_nil(),
              "stats" => []
            }
          ]

        nil ->
          case chunk |> Text.strip_html() |> blank_to_nil() do
            nil -> []
            text -> [%{"kind" => "passive", "title" => nil, "text" => text, "stats" => []}]
          end
      end
    end)
  end

  ## Helpers

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  defp join_or_nil([]), do: nil
  defp join_or_nil(texts), do: Enum.join(texts, "\n")
end
