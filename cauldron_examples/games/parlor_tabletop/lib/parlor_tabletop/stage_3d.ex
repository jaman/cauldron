defmodule ParlorTabletop.Stage3D do
  @moduledoc """
  3D tabletop stage builder using `Cauldron3D.Scene` primitives.

  Constructs a warm, tactile parlor table with wooden rails, brass trim, selectable cloth/wood
  surface themes, soft overhead shadow-casting lighting, and 3D card/tile placement helpers
  ready for `CauldronGPU` (Metal/Vulkan) or `Cauldron3D.Net` (Three.js).
  """

  alias Cauldron3D.Scene.{Camera, Light, Material, Mesh, Transform}

  @type theme :: :emerald_felt | :kyoto_cedar | :midnight_velvet | :warm_oak

  @themes %{
    emerald_felt: %{
      surface: {0.09, 0.28, 0.19, 1.0},
      surface_roughness: 0.92,
      rail: {0.25, 0.14, 0.08, 1.0},
      rail_roughness: 0.42,
      trim: {0.82, 0.68, 0.34, 1.0},
      lamp: {1.0, 0.94, 0.82}
    },
    kyoto_cedar: %{
      surface: {0.13, 0.19, 0.30, 1.0},
      surface_roughness: 0.88,
      rail: {0.62, 0.44, 0.27, 1.0},
      rail_roughness: 0.48,
      trim: {0.74, 0.19, 0.15, 1.0},
      lamp: {1.0, 0.91, 0.78}
    },
    midnight_velvet: %{
      surface: {0.11, 0.11, 0.22, 1.0},
      surface_roughness: 0.95,
      rail: {0.14, 0.10, 0.12, 1.0},
      rail_roughness: 0.35,
      trim: {0.86, 0.74, 0.44, 1.0},
      lamp: {0.95, 0.92, 1.0}
    },
    warm_oak: %{
      surface: {0.72, 0.63, 0.49, 1.0},
      surface_roughness: 0.76,
      rail: {0.36, 0.23, 0.13, 1.0},
      rail_roughness: 0.45,
      trim: {0.78, 0.64, 0.36, 1.0},
      lamp: {1.0, 0.95, 0.86}
    }
  }

  @doc "Available parlor table themes."
  @spec themes() :: [theme()]
  def themes, do: Map.keys(@themes)

  @doc "Paths to the Blender-authored 3D GLB assets shipped in `priv/assets/models/`."
  @spec model_paths() :: %{atom() => Path.t()}
  def model_paths do
    root = Application.app_dir(:parlor_tabletop, "priv/assets/models")

    %{
      mahjong_tile: Path.join(root, "mahjong_tile.glb"),
      letter_tile: Path.join(root, "letter_tile.glb"),
      playing_card: Path.join(root, "playing_card.glb"),
      hanafuda_card: Path.join(root, "hanafuda_card.glb")
    }
  end

  @doc "Paths to the `imachine` PBR tabletop textures shipped in `priv/assets/textures/`."
  @spec texture_paths() :: %{atom() => Path.t()}
  def texture_paths do
    root = Application.app_dir(:parlor_tabletop, "priv/assets/textures")

    %{
      ivory: Path.join(root, "ivory_texture.png"),
      jade_back: Path.join(root, "jade_back.png"),
      maple_wood: Path.join(root, "maple_wood.png"),
      riichi_wool_felt: Path.join(root, "riichi_wool_felt.png"),
      card_back_filigree: Path.join(root, "card_back_filigree.png")
    }
  end

  @doc "Returns the studio-rendered Mahjong tile image path for `suit` and `value`."
  @spec mahjong_tile_image(atom(), term()) :: Path.t()
  def mahjong_tile_image(suit, value) do
    Application.app_dir(:parlor_tabletop, "priv/assets/mahjong/#{suit}_#{value}.png")
  end

  @doc "Returns the studio-rendered Hanafuda Bright card image path for `month` and `kind`."
  @spec hanafuda_card_image(pos_integer(), atom()) :: Path.t()
  def hanafuda_card_image(month, kind) do
    Application.app_dir(:parlor_tabletop, "priv/assets/hanafuda/month_#{month}_#{kind}.png")
  end

  @doc "Builds the materials, lights, hero camera, and table geometry descriptors for `theme`."
  @spec build(theme()) :: map()
  def build(theme \\ :emerald_felt) do
    palette = Map.fetch!(@themes, theme)

    %{
      theme: theme,
      camera: %Camera{
        position: {0.0, 2.35, 1.55},
        rotation: {:math.sin(-0.475), 0.0, 0.0, :math.cos(-0.475)},
        fov_y: 0.74
      },
      lights: [
        %Light{
          kind: :directional,
          color: palette.lamp,
          intensity: 1.85,
          direction: {-0.18, -1.0, -0.22},
          shadows: true
        },
        %Light{
          kind: :point,
          color: palette.lamp,
          intensity: 1.2,
          position: {0.0, 2.2, 0.0},
          range: 6.0
        },
        %Light{
          kind: :point,
          color: {0.75, 0.82, 0.95},
          intensity: 0.45,
          position: {-1.8, 1.4, -1.4},
          range: 5.0
        }
      ],
      materials: %{
        surface: %Material{
          base_color: palette.surface,
          roughness: palette.surface_roughness,
          metallic: 0.0
        },
        rail: %Material{
          base_color: palette.rail,
          roughness: palette.rail_roughness,
          metallic: 0.05
        },
        trim: %Material{
          base_color: palette.trim,
          roughness: 0.28,
          metallic: 0.82
        },
        tile_ivory: %Material{
          base_color: {0.96, 0.94, 0.88, 1.0},
          roughness: 0.22,
          metallic: 0.02
        },
        tile_wood: %Material{
          base_color: {0.83, 0.67, 0.45, 1.0},
          roughness: 0.55,
          metallic: 0.0
        }
      },
      meshes: %{
        table_bed: box_mesh(1.8, 0.06, 1.25),
        rail_long: box_mesh(1.94, 0.11, 0.08),
        rail_short: box_mesh(0.08, 0.11, 1.39),
        card: box_mesh(0.09, 0.004, 0.13),
        mahjong_tile: box_mesh(0.044, 0.026, 0.06),
        letter_tile: box_mesh(0.068, 0.016, 0.068)
      },
      table_transforms: [
        {:table_bed, :surface, Transform.new(position: {0.0, -0.03, 0.0})},
        {:rail_long, :rail, Transform.new(position: {0.0, 0.015, -0.66})},
        {:rail_long, :rail, Transform.new(position: {0.0, 0.015, 0.66})},
        {:rail_short, :rail, Transform.new(position: {-0.93, 0.015, 0.0})},
        {:rail_short, :rail, Transform.new(position: {0.93, 0.015, 0.0})}
      ]
    }
  end

  @doc "Computes a seat's world `{x, z}` table edge anchor for `seat_index` out of `seat_count`."
  @spec seat_anchor(pos_integer(), pos_integer()) :: {float(), float()}
  def seat_anchor(seat_index, seat_count) when seat_index >= 1 and seat_count >= 2 do
    angle = :math.pi() / 2 + (seat_index - 1) * (2 * :math.pi() / seat_count)
    {Float.round(0.68 * :math.cos(angle), 4), Float.round(0.46 * :math.sin(angle), 4)}
  end

  defp box_mesh(w, h, d) do
    hx = w / 2
    hy = h / 2
    hz = d / 2

    vertices = [
      %{position: {-hx, hy, hz}, normal: {0.0, 1.0, 0.0}, uv: {0.0, 1.0}},
      %{position: {hx, hy, hz}, normal: {0.0, 1.0, 0.0}, uv: {1.0, 1.0}},
      %{position: {hx, hy, -hz}, normal: {0.0, 1.0, 0.0}, uv: {1.0, 0.0}},
      %{position: {-hx, hy, -hz}, normal: {0.0, 1.0, 0.0}, uv: {0.0, 0.0}},
      %{position: {-hx, -hy, hz}, normal: {0.0, -1.0, 0.0}, uv: {0.0, 0.0}},
      %{position: {hx, -hy, hz}, normal: {0.0, -1.0, 0.0}, uv: {1.0, 0.0}},
      %{position: {hx, -hy, -hz}, normal: {0.0, -1.0, 0.0}, uv: {1.0, 1.0}},
      %{position: {-hx, -hy, -hz}, normal: {0.0, -1.0, 0.0}, uv: {0.0, 1.0}}
    ]

    indices = [
      0,
      1,
      2,
      0,
      2,
      3,
      4,
      6,
      5,
      4,
      7,
      6,
      0,
      4,
      5,
      0,
      5,
      1,
      2,
      6,
      7,
      2,
      7,
      3,
      1,
      5,
      6,
      1,
      6,
      2,
      3,
      7,
      4,
      3,
      4,
      0
    ]

    Mesh.new(vertices, indices)
  end
end
