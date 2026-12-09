defmodule Cauldron3D.Scene.Character.Dye do
  @moduledoc """
  Equip-time material tinting and 3-channel RGBA dye-mask texture baking for
  `Cauldron3D.Scene.Character`.

  Material zones follow the Golden Mannequin naming convention in `WARDROBE.md`:

    * `"skin"` -> `:skin`
    * `"hair"` -> `:hair`
    * `"eyes"` -> `:eyes`
    * `"dye_primary"` -> `:primary`
    * `"dye_secondary"` -> `:secondary`
    * `"dye_trim"` -> `:trim`

  Because dyeing runs once on equip (multiplying material `base_color` or baking a fresh
  RGBA `Cauldron3D.Scene.Texture`), it requires no shader changes and works identically
  across `CauldronGPU`, `Cauldron3D.Net`, `Cauldron3D.Kino`, and `Cauldron3D.Scene.Software`.
  """

  alias Cauldron3D.Scene.Texture

  @default_zones %{
    "skin" => :skin,
    "hair" => :hair,
    "eyes" => :eyes,
    "dye_primary" => :primary,
    "dye_secondary" => :secondary,
    "dye_trim" => :trim
  }

  @type color ::
          {number(), number(), number()}
          | {number(), number(), number(), number()}

  @type normalized_rgba :: {float(), float(), float(), float()}

  @doc "The default mapping from glTF material names to color zone atoms."
  @spec default_zones() :: %{String.t() => atom()}
  def default_zones, do: @default_zones

  @doc """
  Normalizes an RGB or RGBA color tuple to floats in `0.0..1.0`.
  Tuples with any component greater than `1.0` are treated as 0..255 byte values.
  """
  @spec normalize(color()) :: normalized_rgba()
  def normalize({r, g, b}), do: normalize({r, g, b, 255})

  def normalize({r, g, b, a}) do
    if r > 1 or g > 1 or b > 1 or a > 1 do
      {clamp01(r / 255.0), clamp01(g / 255.0), clamp01(b / 255.0), clamp01(a / 255.0)}
    else
      {clamp01(r * 1.0), clamp01(g * 1.0), clamp01(b * 1.0), clamp01(a * 1.0)}
    end
  end

  @doc "Multiplies a material's normalized `base_color` by `tint`."
  @spec multiply(normalized_rgba(), color()) :: normalized_rgba()
  def multiply({br, bg, bb, ba}, tint) do
    {tr, tg, tb, ta} = normalize(tint)
    {br * tr, bg * tg, bb * tb, ba * ta}
  end

  @doc """
  Returns `document` with every glTF material whose name maps to a key in `colors`
  multiplied by that zone's color.

  Pass `material_zones: %{name => zone}` in `opts` to extend or override `default_zones/0`.
  """
  @spec tint_document(map(), %{optional(atom()) => color()}, keyword()) :: map()
  def tint_document(document, colors, _opts \\ [])

  def tint_document(document, colors, _opts) when map_size(colors) == 0, do: document

  def tint_document(document, colors, opts) do
    zones = Map.merge(@default_zones, Keyword.get(opts, :material_zones, %{}))

    materials =
      Enum.map(document.materials, fn material ->
        with name when is_binary(name) <- Map.get(material, :name),
             {:ok, zone} <- Map.fetch(zones, name),
             {:ok, tint} <- Map.fetch(colors, zone) do
          %{material | base_color: multiply(material.base_color, tint)}
        else
          _unchanged -> material
        end
      end)

    %{document | materials: materials}
  end

  @doc """
  Bakes a dyed raw RGBA `Cauldron3D.Scene.Texture` from a `base` texture and a 3-channel
  `mask` texture of identical dimensions (`R` = `:primary`, `G` = `:secondary`, `B` = `:trim`).

  Unmasked regions (`R = G = B = 0`) keep their original pixel color untouched.
  """
  @spec bake_dyed_texture(Texture.t(), Texture.t(), %{optional(atom()) => color()}) ::
          {:ok, Texture.t()} | {:error, term()}
  def bake_dyed_texture(
        %Texture{encoding: :raw, width: w, height: h, pixels: base_px} = base,
        %Texture{encoding: :raw, width: w, height: h, pixels: mask_px},
        colors
      ) do
    palette = {zone_rgb(colors, :primary), zone_rgb(colors, :secondary), zone_rgb(colors, :trim)}
    pixels = dye_pixels(base_px, mask_px, palette, [])
    {:ok, %{base | pixels: IO.iodata_to_binary(pixels)}}
  end

  def bake_dyed_texture(%Texture{encoding: enc}, _mask, _colors) when enc != :raw,
    do: {:error, {:encoded_texture, :base}}

  def bake_dyed_texture(_base, %Texture{encoding: enc}, _colors) when enc != :raw,
    do: {:error, {:encoded_texture, :mask}}

  def bake_dyed_texture(_base, _mask, _colors), do: {:error, :size_mismatch}

  defp dye_pixels(<<>>, <<>>, _palette, acc), do: Enum.reverse(acc)

  defp dye_pixels(
         <<r, g, b, a, rest_base::binary>>,
         <<mr, mg, mb, _ma, rest_mask::binary>>,
         palette,
         acc
       ) do
    pixel = blend_pixel({r, g, b, a}, {mr, mg, mb}, palette)
    dye_pixels(rest_base, rest_mask, palette, [pixel | acc])
  end

  defp blend_pixel({r, g, b, a}, {0, 0, 0}, _palette), do: <<r, g, b, a>>

  defp blend_pixel({r, g, b, a}, {mr, mg, mb}, {{pr, pg, pb}, {sr, sg, sb}, {tr, tg, tb}}) do
    wr = mr / 255.0
    wg = mg / 255.0
    wb = mb / 255.0
    total = min(1.0, wr + wg + wb)
    keep = 1.0 - total

    nr = clamp_byte(r * (keep + wr * pr + wg * sr + wb * tr))
    ng = clamp_byte(g * (keep + wr * pg + wg * sg + wb * tg))
    nb = clamp_byte(b * (keep + wr * pb + wg * sb + wb * tb))
    <<nr, ng, nb, a>>
  end

  defp zone_rgb(colors, zone) do
    case Map.fetch(colors, zone) do
      {:ok, color} ->
        {r, g, b, _a} = normalize(color)
        {r, g, b}

      :error ->
        {1.0, 1.0, 1.0}
    end
  end

  defp clamp01(value), do: value |> max(0.0) |> min(1.0)
  defp clamp_byte(value), do: value |> round() |> max(0) |> min(255)
end
