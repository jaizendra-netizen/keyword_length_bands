defmodule KeywordLengthBandsTest do
  use ExUnit.Case

  import ExUnit.CaptureIO

  test "band boundaries with the default limits" do
    assert KeywordLengthBands.band(1) == :head
    assert KeywordLengthBands.band(2) == :body
    assert KeywordLengthBands.band(3) == :body
    assert KeywordLengthBands.band(4) == :long_tail
    assert KeywordLengthBands.band(9) == :long_tail
  end

  test "band boundaries with limits set by you" do
    assert KeywordLengthBands.band(2, 3, 5) == :head
    assert KeywordLengthBands.band(3, 3, 5) == :body
    assert KeywordLengthBands.band(4, 3, 5) == :body
    assert KeywordLengthBands.band(5, 3, 5) == :long_tail
    assert KeywordLengthBands.check_limits(2, 4) == :ok
    assert {:error, _} = KeywordLengthBands.check_limits(1, 4)
    assert {:error, _} = KeywordLengthBands.check_limits(4, 4)
  end

  test "ratio is exact, rounds half up and gives n/a for a zero denominator" do
    assert KeywordLengthBands.ratio(2, 12, 100, 1) == "16.7"
    assert KeywordLengthBands.ratio(5, 12, 100, 1) == "41.7"
    assert KeywordLengthBands.ratio(1, 8, 100, 1) == "12.5"
    assert KeywordLengthBands.ratio(1, 8, 100, 2) == "12.50"
    assert KeywordLengthBands.ratio(1, 4, 1, 1) == "0.3"
    assert KeywordLengthBands.ratio(0, 5, 100, 1) == "0.0"
    assert KeywordLengthBands.ratio(3, 0, 100, 1) == "n/a"
  end

  test "words are whitespace-separated tokens after trimming" do
    {:ok, %{keywords: [a, b]}} = KeywordLengthBands.parse("keyword\n  one   two  \nsingle\n")
    assert a.words == 2 and a.keyword == "one two"
    assert b.words == 1
  end

  test "duplicates are counted once, first row wins, and are reported" do
    {:ok, p} = KeywordLengthBands.parse("keyword,volume\nCRM Audit,300\ncrm  audit,150\nother,10\n")
    assert Enum.map(p.keywords, &{&1.keyword, &1.volume}) == [{"CRM Audit", 300}, {"other", 10}]
    assert p.duplicates == ["crm audit"]
  end

  test "sample.csv numbers shown in the README (hand-checked)" do
    {:ok, p} = KeywordLengthBands.parse(File.read!("sample.csv"))
    # 13 rows, one duplicate row removed -> 12 keywords
    assert length(p.keywords) == 12
    assert p.duplicates == ["crm audit"]
    [head, body, long] = KeywordLengthBands.summarize(p)
    # head: crm 9000 + email 6000
    assert {head.keywords, head.volume, head.words_total} == {2, 15_000, 2}
    # body: 2400 + 300 + 1800 + 720 + 200 = 5420 ; words 2+2+2+3+3 = 12
    assert {body.keywords, body.volume} == {5, 5420}
    # long tail: 260 + 90 + 40 + 320 + 110 = 820 ; words 5+8+6+6+6 = 31
    assert {long.keywords, long.volume, long.words_total} == {5, 820, 31}
    assert body.words_total == 12
    assert Enum.map(body.top, & &1.keyword) == ["crm software", "lead scoring", "lead scoring model"]
    assert Enum.map(long.top, & &1.keyword) == ["free crm software for small business", "best crm for small teams", "what is a lead scoring model"]
    out = KeywordLengthBands.render(p)
    # shares of 12 keywords: 2/12 = 16.7, 5/12 = 41.7 ; shares of 21240 volume: 70.6, 25.5, 3.9
    assert out =~ "keywords: 12"
    assert out =~ "duplicates removed: 1 (crm audit)"
    assert out =~ ~r/head\s+1\s+2\s+16\.7\s+15000\s+70\.6\s+1\.0/
    assert out =~ ~r/body\s+2-3\s+5\s+41\.7\s+5420\s+25\.5\s+2\.4/
    assert out =~ ~r/long tail\s+4\+\s+5\s+41\.7\s+820\s+3\.9\s+6\.2/
  end

  test "without a volume column only counts are shown" do
    {:ok, p} = KeywordLengthBands.parse("keyword\none\ntwo words\nfour words go here\n")
    out = KeywordLengthBands.render(p)
    refute out =~ "volume"
    refute out =~ "top 3"
    assert out =~ ~r/head\s+1\s+1\s+33\.3\s+1\.0/
  end

  test "empty bands print n/a for the average and none for the top list" do
    {:ok, p} = KeywordLengthBands.parse("keyword,volume\none,5\n")
    out = KeywordLengthBands.render(p)
    assert out =~ ~r/body\s+2-3\s+0\s+0\.0\s+0\s+0\.0\s+n\/a/
    assert out =~ "body       none"
  end

  test "custom limits change the bands and the labels" do
    {:ok, p} = KeywordLengthBands.parse("keyword,volume\na b,1\na b c,1\na b c d,1\n")
    out = KeywordLengthBands.render(p, 3, 4)
    assert out =~ ~r/head\s+1-2\s+1/
    assert out =~ ~r/body\s+3\s+1/
    assert out =~ ~r/long tail\s+4\+\s+1/
  end

  test "bad input gives clear errors" do
    assert {:error, "empty input"} = KeywordLengthBands.parse("")
    assert {:error, "no keyword column" <> _} = KeywordLengthBands.parse("term,volume\na,1\n")
    assert {:error, "no keyword rows"} = KeywordLengthBands.parse("keyword,volume\n")
    assert {:error, msg} = KeywordLengthBands.parse("keyword,volume\na,12x\n")
    assert msg =~ "line 2" and msg =~ "volume"
    assert {:error, _} = KeywordLengthBands.parse("keyword,volume\na,-5\n")
    assert {:error, _} = KeywordLengthBands.parse("keyword,volume\na,\n")
    assert {:error, "line 2: keyword is empty"} = KeywordLengthBands.parse("keyword,volume\n  ,5\n")
    assert {:error, "line 2: expected 2 fields" <> _} = KeywordLengthBands.parse("keyword,volume\na\n")
  end

  test "quoted keyword with a comma" do
    {:ok, %{keywords: [k]}} = KeywordLengthBands.parse("keyword,volume\n\"a, b c\",7\n")
    assert k.keyword == "a, b c" and k.words == 3 and k.volume == 7
  end

  test "mix task prints the report" do
    out = capture_io(fn -> Mix.Tasks.KeywordLengthBands.run(["sample.csv"]) end)
    assert out =~ "keywords: 12"
  end

  test "mix task errors on a missing file, bad option and bad limits" do
    assert_raise Mix.Error, ~r/cannot read nope.csv/, fn -> Mix.Tasks.KeywordLengthBands.run(["nope.csv"]) end
    assert_raise Mix.Error, ~r/bad option/, fn -> Mix.Tasks.KeywordLengthBands.run(["sample.csv", "--nope", "1"]) end
    assert_raise Mix.Error, ~r/body-from/, fn -> Mix.Tasks.KeywordLengthBands.run(["sample.csv", "--body-from", "5", "--long-from", "4"]) end
    assert_raise Mix.Error, ~r/usage/, fn -> Mix.Tasks.KeywordLengthBands.run([]) end
  end
end
