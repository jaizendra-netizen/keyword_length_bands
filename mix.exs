defmodule KeywordLengthBands.MixProject do
  use Mix.Project

  def project do
    [
      app: :keyword_length_bands,
      version: "1.0.0",
      elixir: "~> 1.14",
      start_permanent: false,
      deps: [{:ex_doc, "~> 0.34", only: :dev, runtime: false}],
      docs: [main: "readme", extras: ["README.md"], source_url: "https://github.com/jaizendra-netizen/keyword_length_bands", homepage_url: "https://www.onegtmlab.dev/glossary/long-tail-keywords"],
      description: "Elixir library and Mix task that splits a keyword list from a CSV into head, body and long-tail bands by word count and shows counts, search volume and top keywords per band.",
      package: [
        licenses: ["MIT"],
        files: ~w(lib test mix.exs README.md LICENSE),
        links: %{
          "GitHub" => "https://github.com/jaizendra-netizen/keyword_length_bands",
          "Website" => "https://www.onegtmlab.dev/glossary/long-tail-keywords"
        }
      ]
    ]
  end

  def application, do: [extra_applications: [:logger]]
end
