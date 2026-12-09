defmodule Cauldron.Parlor.QR do
  @moduledoc """
  Pure-Elixir ISO/IEC 18004 QR Code encoder (Versions 1–4, Byte mode, Error Correction L).

  Encodes local Parlor join URLs (up to 78 bytes) into a scannable QR matrix with zero
  external dependencies, and renders the matrix to SVG (`to_svg/2`) or a `Cauldron2D.Picture`
  (`to_picture/2`).
  """

  import Bitwise

  alias Cauldron2D.Picture

  @type matrix :: %{
          version: pos_integer(),
          size: pos_integer(),
          modules: [[boolean()]]
        }

  @gf_poly 0x11D
  @format_poly 0x537
  @format_mask 0x5412
  @ec_level_l 0b01
  @pad_bytes {0xEC, 0x11}

  @versions [
    %{version: 1, size: 21, max_bytes: 17, data_cw: 19, ec_cw: 7, align: []},
    %{version: 2, size: 25, max_bytes: 32, data_cw: 34, ec_cw: 10, align: [18]},
    %{version: 3, size: 29, max_bytes: 53, data_cw: 55, ec_cw: 15, align: [22]},
    %{version: 4, size: 33, max_bytes: 78, data_cw: 80, ec_cw: 20, align: [26]}
  ]

  @doc "Encodes `text` (1..78 bytes) into a QR matrix."
  @spec encode(String.t()) :: {:ok, matrix()} | {:error, :empty | :too_long}
  def encode(""), do: {:error, :empty}

  def encode(text) when is_binary(text) do
    case select_version(byte_size(text)) do
      nil ->
        {:error, :too_long}

      spec ->
        codewords =
          encode_data(text, spec.data_cw) ++
            rs_encode(encode_data(text, spec.data_cw), spec.ec_cw)

        bits = codewords_to_bits(codewords)
        {reserved, base} = build_function_patterns(spec)
        placed = place_data(base, reserved, spec.size, bits)
        {best_mask, masked} = choose_mask(placed, reserved, spec.size)
        final_grid = place_format(masked, spec.size, best_mask)

        {:ok,
         %{version: spec.version, size: spec.size, modules: grid_to_rows(final_grid, spec.size)}}
    end
  end

  @doc "Encodes `text` into a QR matrix, raising on invalid length."
  @spec encode!(String.t()) :: matrix()
  def encode!(text) do
    {:ok, matrix} = encode(text)
    matrix
  end

  @doc """
  Renders `matrix` to an inline SVG string using iodata.

  Options: `:quiet` (quiet zone modules, default `4`), `:scale` (pixels per module, default `8`),
  `:dark` (fill color, default `"#111111"`), `:light` (background color, default `"#ffffff"`).
  """
  @spec to_svg(matrix(), keyword()) :: String.t()
  def to_svg(%{size: size, modules: rows}, opts \\ []) do
    quiet = Keyword.get(opts, :quiet, 4)
    scale = Keyword.get(opts, :scale, 8)
    dark = Keyword.get(opts, :dark, "#111111")
    light = Keyword.get(opts, :light, "#ffffff")
    total = (size + quiet * 2) * scale

    rects =
      rows
      |> Enum.with_index()
      |> Enum.map(fn {row, r} ->
        row
        |> Enum.with_index()
        |> Enum.reduce([], fn
          {true, c}, acc ->
            x = (c + quiet) * scale
            y = (r + quiet) * scale
            [~s(<rect x="#{x}" y="#{y}" width="#{scale}" height="#{scale}"/>) | acc]

          {false, _c}, acc ->
            acc
        end)
      end)

    [
      ~s(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 #{total} #{total}" width="#{total}" height="#{total}" shape-rendering="crispEdges">),
      ~s(<rect width="100%" height="100%" fill="#{light}"/>),
      ~s(<g fill="#{dark}">),
      rects,
      "</g></svg>"
    ]
    |> IO.iodata_to_binary()
  end

  @doc """
  Renders `matrix` to a `Cauldron2D.Picture` for direct display in 2D/native scenes.

  Options: `:quiet` (default `2`), `:dark` (hex color, default `"#111111"`),
  `:light` (hex color, default `"#f7f4ec"`).
  """
  @spec to_picture(matrix(), keyword()) :: Picture.t()
  def to_picture(%{size: size, modules: rows}, opts \\ []) do
    quiet = Keyword.get(opts, :quiet, 2)
    dark = Keyword.get(opts, :dark, "#111111")
    light = Keyword.get(opts, :light, "#f7f4ec")
    full_width = size + quiet * 2
    border_line = String.duplicate(".", full_width)
    margin = String.duplicate(".", quiet)

    body_lines = Enum.map(rows, &picture_row(&1, margin))

    lines =
      List.duplicate(border_line, quiet) ++ body_lines ++ List.duplicate(border_line, quiet)

    Picture.sprite(Enum.join(lines, "\n"), "#": dark, .: light)
  end

  defp picture_row(row, margin) do
    cells = Enum.map_join(row, &pixel_char/1)
    margin <> cells <> margin
  end

  defp pixel_char(true), do: "#"
  defp pixel_char(false), do: "."

  defp select_version(len), do: Enum.find(@versions, &(&1.max_bytes >= len))

  defp encode_data(text, data_cw) do
    len = byte_size(text)
    header = <<0b0100::4, len::8, text::binary, 0::4>>
    bytes = :binary.bin_to_list(header)
    pad_codewords(bytes, data_cw, 0)
  end

  defp pad_codewords(bytes, target, _idx) when length(bytes) >= target,
    do: Enum.take(bytes, target)

  defp pad_codewords(bytes, target, idx) do
    pad = elem(@pad_bytes, rem(idx, 2))
    pad_codewords(bytes ++ [pad], target, idx + 1)
  end

  defp rs_encode(data, ec_count) do
    gen = rs_generator(ec_count)
    padded = data ++ List.duplicate(0, ec_count)
    rs_remainder(padded, gen, length(data))
  end

  defp rs_remainder(rem_list, _gen, 0), do: rem_list

  defp rs_remainder([lead | rest], gen, steps) do
    next =
      if lead == 0 do
        rest
      else
        gen_tail = tl(gen)
        {head, tail} = Enum.split(rest, length(gen_tail))

        updated =
          Enum.zip_with(head, gen_tail, fn r, g -> bxor(r, gf_mul(g, lead)) end)

        updated ++ tail
      end

    rs_remainder(next, gen, steps - 1)
  end

  defp rs_generator(degree) do
    Enum.reduce(0..(degree - 1), [1], fn i, poly ->
      poly_mul(poly, [1, gf_pow(2, i)])
    end)
  end

  defp poly_mul(p1, p2) do
    size = length(p1) + length(p2) - 1
    acc = :array.new(size, default: 0)

    result =
      p1
      |> Enum.with_index()
      |> Enum.reduce(acc, fn {a, i}, outer ->
        p2
        |> Enum.with_index()
        |> Enum.reduce(outer, fn {b, j}, inner ->
          idx = i + j
          :array.set(idx, bxor(:array.get(idx, inner), gf_mul(a, b)), inner)
        end)
      end)

    :array.to_list(result)
  end

  defp gf_mul(0, _b), do: 0
  defp gf_mul(_a, 0), do: 0

  defp gf_mul(a, b) do
    Enum.reduce(0..7, {a, b, 0}, fn _bit, {x, y, acc} ->
      acc = if (y &&& 1) == 1, do: bxor(acc, x), else: acc
      x = x <<< 1
      x = if (x &&& 0x100) != 0, do: bxor(x, @gf_poly), else: x
      {x, y >>> 1, acc}
    end)
    |> elem(2)
  end

  defp gf_pow(_base, 0), do: 1
  defp gf_pow(base, exp), do: Enum.reduce(1..exp, 1, fn _, acc -> gf_mul(acc, base) end)

  defp codewords_to_bits(codewords) do
    Enum.flat_map(codewords, fn byte ->
      for shift <- 7..0//-1, do: (byte >>> shift &&& 1) == 1
    end)
  end

  defp build_function_patterns(%{size: size, version: version, align: align}) do
    {%{}, %{}}
    |> add_finder(0, 0, size)
    |> add_finder(0, size - 7, size)
    |> add_finder(size - 7, 0, size)
    |> add_timing(size)
    |> add_alignments(align)
    |> add_dark_module(version)
    |> reserve_format_areas(size)
  end

  defp add_finder(state, row, col, size) do
    coords = for dr <- -1..7, dc <- -1..7, do: {dr, dc, row + dr, col + dc}

    Enum.reduce(coords, state, fn {dr, dc, rr, cc}, acc ->
      put_finder_cell(acc, dr, dc, rr, cc, size)
    end)
  end

  defp put_finder_cell({r_acc, g_acc}, dr, dc, rr, cc, size)
       when rr >= 0 and rr < size and cc >= 0 and cc < size do
    {Map.put(r_acc, {rr, cc}, true), Map.put(g_acc, {rr, cc}, finder_dark?(dr, dc))}
  end

  defp put_finder_cell(acc, _dr, _dc, _rr, _cc, _size), do: acc

  defp finder_dark?(dr, dc) when dr < 0 or dc < 0 or dr > 6 or dc > 6, do: false
  defp finder_dark?(dr, dc) when dr in [0, 6] or dc in [0, 6], do: true
  defp finder_dark?(dr, dc) when dr in 2..4 and dc in 2..4, do: true
  defp finder_dark?(_dr, _dc), do: false

  defp add_timing({res, grid}, size) do
    Enum.reduce(8..(size - 9), {res, grid}, fn i, {r_acc, g_acc} ->
      dark? = rem(i, 2) == 0

      {
        r_acc |> Map.put({6, i}, true) |> Map.put({i, 6}, true),
        g_acc |> Map.put({6, i}, dark?) |> Map.put({i, 6}, dark?)
      }
    end)
  end

  defp add_alignments(state, []), do: state

  defp add_alignments(state, [center]) do
    Enum.reduce(-2..2, state, fn dr, acc ->
      Enum.reduce(-2..2, acc, fn dc, {r_acc, g_acc} ->
        dark? = max(abs(dr), abs(dc)) != 1
        pos = {center + dr, center + dc}
        {Map.put(r_acc, pos, true), Map.put(g_acc, pos, dark?)}
      end)
    end)
  end

  defp add_dark_module({res, grid}, version) do
    pos = {4 * version + 9, 8}
    {Map.put(res, pos, true), Map.put(grid, pos, true)}
  end

  defp reserve_format_areas({res, grid}, size) do
    coords =
      for(i <- 0..8, i != 6, do: {8, i}) ++
        for(i <- 0..8, i != 6, do: {i, 8}) ++
        for(i <- (size - 8)..(size - 1), do: {8, i}) ++
        for(i <- (size - 7)..(size - 1), do: {i, 8})

    res = Enum.reduce(coords, res, &Map.put(&2, &1, true))
    {res, grid}
  end

  defp place_data(grid, reserved, size, bits) do
    coords = zigzag_coords(size, reserved)

    coords
    |> Enum.with_index()
    |> Enum.reduce(grid, fn {pos, idx}, acc ->
      bit = Enum.at(bits, idx, false)
      Map.put(acc, pos, bit)
    end)
  end

  defp zigzag_coords(size, reserved) do
    col_pairs(size - 1)
    |> Enum.with_index()
    |> Enum.flat_map(fn {right_col, pair_idx} ->
      rows = if rem(pair_idx, 2) == 0, do: (size - 1)..0//-1, else: 0..(size - 1)

      for r <- rows,
          c <- [right_col, right_col - 1],
          not Map.has_key?(reserved, {r, c}),
          do: {r, c}
    end)
  end

  defp col_pairs(col) when col <= 0, do: []
  defp col_pairs(6), do: col_pairs(5)
  defp col_pairs(col), do: [col | col_pairs(col - 2)]

  defp choose_mask(grid, reserved, size) do
    0..7
    |> Enum.map(fn mask_id ->
      candidate = apply_mask(grid, reserved, size, mask_id)
      {penalty(candidate, size), mask_id, candidate}
    end)
    |> Enum.min_by(&elem(&1, 0))
    |> then(fn {_score, mask_id, candidate} -> {mask_id, candidate} end)
  end

  defp apply_mask(grid, reserved, size, mask_id) do
    coords =
      for r <- 0..(size - 1), c <- 0..(size - 1), not Map.has_key?(reserved, {r, c}), do: {r, c}

    Enum.reduce(coords, grid, fn {r, c} = pos, acc ->
      val = Map.get(acc, pos, false)
      Map.put(acc, pos, maybe_flip(val, mask_condition?(mask_id, r, c)))
    end)
  end

  defp maybe_flip(val, true), do: not val
  defp maybe_flip(val, false), do: val

  defp mask_condition?(0, r, c), do: rem(r + c, 2) == 0
  defp mask_condition?(1, r, _c), do: rem(r, 2) == 0
  defp mask_condition?(2, _r, c), do: rem(c, 3) == 0
  defp mask_condition?(3, r, c), do: rem(r + c, 3) == 0
  defp mask_condition?(4, r, c), do: rem(div(r, 2) + div(c, 3), 2) == 0
  defp mask_condition?(5, r, c), do: rem(r * c, 2) + rem(r * c, 3) == 0
  defp mask_condition?(6, r, c), do: rem(rem(r * c, 2) + rem(r * c, 3), 2) == 0
  defp mask_condition?(7, r, c), do: rem(rem(r + c, 2) + rem(r * c, 3), 2) == 0

  defp penalty(grid, size) do
    rows = grid_to_rows(grid, size)
    cols = for c <- 0..(size - 1), do: for(r <- 0..(size - 1), do: Map.get(grid, {r, c}, false))
    run_penalty(rows) + run_penalty(cols) + balance_penalty(rows, size)
  end

  defp run_penalty(lines), do: Enum.reduce(lines, 0, &(&2 + line_run_penalty(&1)))

  defp line_run_penalty(line) do
    line
    |> Enum.chunk_by(& &1)
    |> Enum.reduce(0, &chunk_penalty/2)
  end

  defp chunk_penalty(chunk, acc) when length(chunk) >= 5, do: acc + 3 + (length(chunk) - 5)
  defp chunk_penalty(_chunk, acc), do: acc

  defp balance_penalty(rows, size) do
    dark = Enum.reduce(rows, 0, fn row, acc -> acc + Enum.count(row, & &1) end)
    pct = div(dark * 100, size * size)
    div(abs(pct - 50), 5) * 10
  end

  defp place_format(grid, size, mask_id) do
    bits = format_bits(mask_id)

    strip_a = [
      {8, 0},
      {8, 1},
      {8, 2},
      {8, 3},
      {8, 4},
      {8, 5},
      {8, 7},
      {8, 8},
      {7, 8},
      {5, 8},
      {4, 8},
      {3, 8},
      {2, 8},
      {1, 8},
      {0, 8}
    ]

    strip_b = [
      {size - 1, 8},
      {size - 2, 8},
      {size - 3, 8},
      {size - 4, 8},
      {size - 5, 8},
      {size - 6, 8},
      {size - 7, 8},
      {8, size - 8},
      {8, size - 7},
      {8, size - 6},
      {8, size - 5},
      {8, size - 4},
      {8, size - 3},
      {8, size - 2},
      {8, size - 1}
    ]

    grid
    |> write_strip(strip_a, bits)
    |> write_strip(strip_b, bits)
  end

  defp format_bits(mask_id) do
    data = @ec_level_l <<< 3 ||| mask_id
    rem_bits = bch_remainder(data <<< 10, @format_poly, 14)
    encoded = bxor(data <<< 10 ||| rem_bits, @format_mask)
    for shift <- 14..0//-1, do: (encoded >>> shift &&& 1) == 1
  end

  defp bch_remainder(val, _poly, bit) when bit < 10, do: val

  defp bch_remainder(val, poly, bit) do
    next = if (val &&& 1 <<< bit) != 0, do: bxor(val, poly <<< (bit - 10)), else: val
    bch_remainder(next, poly, bit - 1)
  end

  defp write_strip(grid, coords, bits) do
    coords
    |> Enum.zip(bits)
    |> Enum.reduce(grid, fn {pos, bit}, acc -> Map.put(acc, pos, bit) end)
  end

  defp grid_to_rows(grid, size) do
    for r <- 0..(size - 1) do
      for c <- 0..(size - 1), do: Map.get(grid, {r, c}, false)
    end
  end
end
