defmodule Monex.Money do
  @moduledoc """
  Formatting for money amounts, which are stored as integer cents everywhere.
  Mirrors the frontend's `formatMoney` (`$ 1,234.56`).
  """

  @doc """
  Formats an amount in cents for display.

  # Examples:
      iex> Monex.Money.format(123_456)
      "$ 1,234.56"

      iex> Monex.Money.format(5)
      "$ 0.05"

      iex> Monex.Money.format(-1500)
      "-$ 15.00"
  """
  @spec format(cents :: integer()) :: String.t()
  def format(cents) when is_integer(cents) and cents < 0, do: "-" <> format(-cents)

  def format(cents) when is_integer(cents) do
    units = cents |> div(100) |> Integer.to_string() |> group_thousands()
    fraction = cents |> rem(100) |> Integer.to_string() |> String.pad_leading(2, "0")

    "$ #{units}.#{fraction}"
  end

  defp group_thousands(digits) do
    digits
    |> String.reverse()
    |> String.graphemes()
    |> Enum.chunk_every(3)
    |> Enum.map_join(",", &Enum.join/1)
    |> String.reverse()
  end
end
