defmodule Blank.AttrStyleTest do
  use ExUnit.Case, async: true

  @root Path.expand("../..", __DIR__)

  # `locals_without_parens` only preserves the no-parentheses form; the formatter
  # never strips parentheses, so a source scan is the only gate.
  test "returns no parenthesised attr declarations under lib" do
    offenders =
      @root
      |> Path.join("lib/**/*.{ex,exs,heex}")
      |> Path.wildcard()
      |> Enum.flat_map(fn path ->
        path
        |> File.stream!()
        |> Enum.with_index(1)
        |> Enum.filter(fn {line, _line_number} -> Regex.match?(~r/\battr\(/, line) end)
        |> Enum.map(fn {_line, line_number} ->
          "#{Path.relative_to(path, @root)}:#{line_number}"
        end)
      end)

    assert offenders == [],
           """
           attr declarations must omit parentheses, e.g. `attr :name, :string`.
           Offenders:
           #{Enum.join(offenders, "\n")}
           """
  end
end
