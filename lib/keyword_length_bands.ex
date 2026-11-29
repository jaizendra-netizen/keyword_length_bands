defmodule KeywordLengthBands do
  @moduledoc """
  Split a keyword list into head, body and long-tail bands by word count.

  Input is a CSV with a `keyword` column and an optional `volume` column (a non-negative
  whole number). Words are the whitespace-separated tokens of the trimmed keyword.

    * head: fewer than `body_from` words (default: 1 word)
    * body: `body_from` or more words but fewer than `long_from` (default: 2 to 3 words)
    * long tail: `long_from` or more words (default: 4 or more)

  `body_from` and `long_from` are parameters set by you, not rules. They must satisfy
  `2 <= body_from < long_from`.

  Keywords that repeat (ignoring case and extra spaces) are counted once; the first row
  wins, including its volume. Shares and averages are rounded half up to one decimal.
  """

  @bands [:head, :body, :long_tail]

  @type keyword_row :: %{keyword: String.t(), words: pos_integer(), volume: non_neg_integer() | nil}
  @type parsed :: %{keywords: [keyword_row], duplicates: [String.t()], has_volume: boolean()}

  @doc "Band name for a word count."
  @spec band(pos_integer(), pos_integer(), pos_integer()) :: :head | :body | :long_tail
  def band(words, body_from \\ 2, long_from \\ 4) do
    cond do
      words < body_from -> :head
      words < long_from -> :body
      true -> :long_tail
    end
  end

  @doc "Check the band limits: `2 <= body_from < long_from`."
  @spec check_limits(integer(), integer()) :: :ok | {:error, String.t()}
  def check_limits(body_from, long_from) do
    if body_from >= 2 and long_from > body_from,
      do: :ok,
      else: {:error, "need 2 <= body-from < long-from, got body-from #{body_from} and long-from #{long_from}"}
  end

  @doc "Parse the CSV text. Duplicate keywords are dropped (first row kept) and listed."
  @spec parse(String.t()) :: {:ok, parsed} | {:error, String.t()}
  def parse(text) do
    lines =
      text
      |> String.replace_prefix("﻿", "")
      |> String.split(~r/\r?\n/)
      |> Enum.with_index(1)
      |> Enum.reject(fn {l, _} -> String.trim(l) == "" end)

    case lines do
      [] ->
        {:error, "empty input"}

      [{header, _} | rows] ->
        cols = header |> split_row() |> Enum.map(&String.downcase/1)

        case Enum.find_index(cols, &(&1 == "keyword")) do
          nil ->
            {:error, "no keyword column (columns needed: keyword, optional volume)"}

          kidx ->
            vidx = Enum.find_index(cols, &(&1 == "volume"))
            build(rows, length(cols), kidx, vidx)
        end
    end
  end

  defp build(rows, ncols, kidx, vidx) do
    result =
      Enum.reduce_while(rows, {:ok, [], MapSet.new(), []}, fn {row, line}, {:ok, acc, seen, dups} ->
        fields = split_row(row)

        with :ok <- check_count(fields, ncols, line),
             {:ok, kw} <- keyword(Enum.at(fields, kidx), line),
             {:ok, vol} <- volume(vidx && Enum.at(fields, vidx), vidx, line) do
          key = String.downcase(kw)

          if MapSet.member?(seen, key) do
            {:cont, {:ok, acc, seen, [key | dups]}}
          else
            row = %{keyword: kw, words: length(String.split(kw)), volume: vol}
            {:cont, {:ok, [row | acc], MapSet.put(seen, key), dups}}
          end
        else
          {:error, _} = err -> {:halt, err}
        end
      end)

    case result do
      {:ok, [], _, _} -> {:error, "no keyword rows"}
      {:ok, acc, _, dups} -> {:ok, %{keywords: Enum.reverse(acc), duplicates: dups |> Enum.reverse() |> Enum.uniq(), has_volume: vidx != nil}}
      {:error, _} = err -> err
    end
  end

  defp check_count(fields, ncols, line) do
    if length(fields) == ncols,
      do: :ok,
      else: {:error, "line #{line}: expected #{ncols} fields, found #{length(fields)}"}
  end

  defp keyword(value, line) do
    kw = value |> String.split() |> Enum.join(" ")
    if kw == "", do: {:error, "line #{line}: keyword is empty"}, else: {:ok, kw}
  end

  defp volume(_value, nil, _line), do: {:ok, nil}

  defp volume(value, _idx, line) do
    case Regex.run(~r/^\d+$/, value) do
      [v] -> {:ok, String.to_integer(v)}
      _ -> {:error, "line #{line}: volume must be a non-negative whole number, got #{inspect(value)}"}
    end
  end

  @doc """
  Per-band summary for parsed keywords. Returns a list of three maps (head, body, long tail)
  with the keys `band`, `keywords`, `words_total`, `volume` and `top` (up to 3 keywords by
  volume, ties by keyword).
  """
  @spec summarize(parsed, pos_integer(), pos_integer()) :: [map()]
  def summarize(%{keywords: kws, has_volume: has_volume}, body_from \\ 2, long_from \\ 4) do
    grouped = Enum.group_by(kws, &band(&1.words, body_from, long_from))

    for b <- @bands do
      rows = Map.get(grouped, b, [])

      %{
        band: b,
        keywords: length(rows),
        words_total: rows |> Enum.map(& &1.words) |> Enum.sum(),
        volume: if(has_volume, do: rows |> Enum.map(& &1.volume) |> Enum.sum()),
        top: if(has_volume, do: rows |> Enum.sort_by(&{-&1.volume, &1.keyword}) |> Enum.take(3), else: [])
      }
    end
  end

  @doc """
  Divide `num / den * mult` exactly (integers only) and format with `decimals` places,
  rounding half up. Returns `"n/a"` when `den` is zero.
  """
  @spec ratio(integer(), integer(), integer(), non_neg_integer()) :: String.t()
  def ratio(_num, 0, _mult, _decimals), do: "n/a"

  def ratio(num, den, mult, decimals) do
    scale = Integer.pow(10, decimals)
    n = num * mult * scale
    rounded = div(n * 2 + den, 2 * den)
    digits = rounded |> Integer.to_string() |> String.pad_leading(decimals + 1, "0")

    if decimals == 0 do
      digits
    else
      {int, frac} = String.split_at(digits, -decimals)
      int <> "." <> frac
    end
  end

  @doc "Printable report: totals, duplicates, band table and top keywords."
  @spec render(parsed, pos_integer(), pos_integer()) :: String.t()
  def render(parsed, body_from \\ 2, long_from \\ 4) do
    total = length(parsed.keywords)
    bands = summarize(parsed, body_from, long_from)
    total_volume = if parsed.has_volume, do: bands |> Enum.map(& &1.volume) |> Enum.sum()

    head_lines =
      ["keywords: #{total}"] ++
        if parsed.duplicates == [],
          do: [],
          else: ["duplicates removed: #{length(parsed.duplicates)} (#{Enum.join(parsed.duplicates, ", ")})"]

    header =
      ["band", "words", "keywords", "share %"] ++
        if(parsed.has_volume, do: ["volume", "volume %"], else: []) ++ ["avg words"]

    body =
      Enum.map(bands, fn b ->
        [label(b.band), words_label(b.band, body_from, long_from), Integer.to_string(b.keywords), ratio(b.keywords, total, 100, 1)] ++
          if(parsed.has_volume,
            do: [Integer.to_string(b.volume), ratio(b.volume, total_volume, 100, 1)],
            else: []
          ) ++ [ratio(b.words_total, b.keywords, 1, 1)]
      end)

    table = table([header | body], [:left, :left | List.duplicate(:right, length(header) - 2)])

    top =
      if parsed.has_volume do
        ["", "top 3 by volume"] ++
          Enum.map(bands, fn b ->
            names = if b.top == [], do: "none", else: Enum.map_join(b.top, ", ", &"#{&1.keyword} (#{&1.volume})")
            String.pad_trailing(label(b.band), 11) <> names
          end)
      else
        []
      end

    Enum.join(head_lines ++ [""] ++ table ++ top, "\n") <> "\n"
  end

  defp label(:head), do: "head"
  defp label(:body), do: "body"
  defp label(:long_tail), do: "long tail"

  defp words_label(:head, body_from, _), do: range(1, body_from - 1)
  defp words_label(:body, body_from, long_from), do: range(body_from, long_from - 1)
  defp words_label(:long_tail, _, long_from), do: "#{long_from}+"

  defp range(a, a), do: Integer.to_string(a)
  defp range(a, b), do: "#{a}-#{b}"

  defp table(rows, aligns) do
    widths =
      rows
      |> Enum.zip_with(& &1)
      |> Enum.map(fn col -> col |> Enum.map(&String.length/1) |> Enum.max() end)

    Enum.map(rows, fn row ->
      [row, widths, aligns]
      |> Enum.zip_with(fn [cell, w, a] -> if a == :left, do: String.pad_trailing(cell, w), else: String.pad_leading(cell, w) end)
      |> Enum.join("  ")
      |> String.trim_trailing()
    end)
  end

  # Comma split that honours double-quoted fields.
  defp split_row(row) do
    row
    |> String.graphemes()
    |> Enum.reduce({[""], false}, fn
      "\"", {[cur | rest], q} -> {[cur | rest], not q}
      ",", {[cur | rest], false} -> {["", cur | rest], false}
      ch, {[cur | rest], q} -> {[cur <> ch | rest], q}
    end)
    |> elem(0)
    |> Enum.reverse()
    |> Enum.map(&String.trim/1)
  end
end
