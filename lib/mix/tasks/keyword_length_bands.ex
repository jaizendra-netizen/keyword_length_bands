defmodule Mix.Tasks.KeywordLengthBands do
  @shortdoc "Split a keyword CSV into head, body and long-tail bands"
  @moduledoc """
  Usage: `mix keyword_length_bands keywords.csv [--body-from 2] [--long-from 4]`

  CSV columns: keyword, optional volume. Head = fewer than `--body-from` words, body = from
  `--body-from` up to `--long-from` minus one, long tail = `--long-from` words or more.
  Both limits are set by you (defaults 2 and 4).
  Background: https://www.onegtmlab.dev/glossary/long-tail-keywords
  """
  use Mix.Task

  @impl true
  def run(args) do
    {opts, files, invalid} = OptionParser.parse(args, strict: [body_from: :integer, long_from: :integer])

    if invalid != [] do
      Mix.raise("error: bad option #{inspect(invalid |> hd() |> elem(0))}; usage: mix keyword_length_bands keywords.csv [--body-from N] [--long-from N]")
    end

    body_from = Keyword.get(opts, :body_from, 2)
    long_from = Keyword.get(opts, :long_from, 4)

    case files do
      [file] ->
        with :ok <- KeywordLengthBands.check_limits(body_from, long_from),
             {:ok, text} <- read(file),
             {:ok, parsed} <- KeywordLengthBands.parse(text) do
          parsed |> KeywordLengthBands.render(body_from, long_from) |> Mix.shell().info()
        else
          {:error, reason} -> Mix.raise("error: #{reason}")
        end

      _ ->
        Mix.raise("usage: mix keyword_length_bands keywords.csv [--body-from N] [--long-from N]")
    end
  end

  defp read(file) do
    case File.read(file) do
      {:ok, text} -> {:ok, text}
      {:error, reason} -> {:error, "cannot read #{file}: #{:file.format_error(reason)}"}
    end
  end
end
