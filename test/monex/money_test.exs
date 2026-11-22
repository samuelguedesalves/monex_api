defmodule Monex.MoneyTest do
  use ExUnit.Case, async: true

  alias Monex.Money

  doctest Money

  describe "format/1" do
    test "formats cents as dollars with two decimals" do
      assert Money.format(0) == "$ 0.00"
      assert Money.format(99) == "$ 0.99"
      assert Money.format(10_001) == "$ 100.01"
    end

    test "groups thousands" do
      assert Money.format(100_000) == "$ 1,000.00"
      assert Money.format(123_456_789) == "$ 1,234,567.89"
    end
  end
end
