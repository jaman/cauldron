defmodule Cauldron2D.Atlas.Facing do
  @moduledoc """
  Which of an art's poses shows a mover, and whether it is mirrored, from the way the mover
  heads as the viewer sees it.

  `toward` is positive when the mover comes toward the viewer and negative when it goes
  away; `across` is positive when it goes to the viewer's right. Only the direction they
  make counts, not their length.

  An art with a three-quarter pose (`:front_side` or `:back_side`) shows one of five poses,
  each covering 45° either side: `:front` coming straight at the viewer, `:front_side`,
  `:side`, `:back_side`, and `:back` going straight away. Any other art shows one of three:
  `:front` within 60° of coming straight at the viewer, `:back` within 60° of going
  straight away, and `:side` between. In `:diagonal` mode, for a view whose screen axes run
  corner to corner, such an art shows one of two: `:front` when the mover comes toward the
  viewer at all, `:back` otherwise.

  The `:side`, `:front_side` and `:back_side` pictures face the viewer's right. Heading
  left, the art's own left-facing picture of that pose shows when it has one
  (`:side_left`, `:front_side_left`, `:back_side_left`), and the right-facing picture
  mirrored when it has not. In `:diagonal` mode the front and back pictures of an art
  without three-quarter poses mirror too.

      iex> Cauldron2D.Atlas.Facing.choose(1.0, 1.0, %{front: [], front_side: [], side: []})
      {:front_side, false}
      iex> Cauldron2D.Atlas.Facing.choose(0.0, -1.0, %{front: [], side: []})
      {:side, true}
  """

  @type mode :: :upright | :diagonal
  @type pose ::
          :front
          | :front_side
          | :side
          | :back_side
          | :back
          | :front_side_left
          | :side_left
          | :back_side_left

  @eighth :math.pi() / 4
  @sixth :math.pi() / 3
  @eight_way [:front, :front_side, :side, :back_side, :back]
  @sided [:front_side, :side, :back_side]
  @left %{front_side: :front_side_left, side: :side_left, back_side: :back_side_left}

  @doc "Every pose name an art may have, right-facing first."
  @spec poses() :: [pose()]
  def poses, do: @eight_way ++ [:front_side_left, :side_left, :back_side_left]

  @doc """
  The pose to draw and whether to mirror it, for a mover heading `toward` and `across` as
  the viewer sees it, among `poses` (an art's pose names, as the keys of a map). See the
  module documentation.
  """
  @spec choose(number(), number(), map(), mode()) :: {pose(), boolean()}
  def choose(toward, across, poses, mode \\ :upright) do
    angle = :math.atan2(abs(across), toward)
    quarters? = Map.has_key?(poses, :front_side) or Map.has_key?(poses, :back_side)
    pose = pose(angle, quarters?, mode)
    mirrored(pose, across < 0, poses, quarters? or mode == :upright)
  end

  defp pose(angle, true, _mode), do: Enum.at(@eight_way, round(angle / @eighth))
  defp pose(angle, false, :diagonal), do: if(angle <= 2 * @eighth, do: :front, else: :back)
  defp pose(angle, false, :upright) when angle < @sixth, do: :front
  defp pose(angle, false, :upright) when angle > 2 * @sixth, do: :back
  defp pose(_angle, false, :upright), do: :side

  defp mirrored(pose, true, poses, _front_back_fixed?) when pose in @sided do
    left = Map.fetch!(@left, pose)
    if Map.has_key?(poses, left), do: {left, false}, else: {pose, true}
  end

  defp mirrored(pose, _left?, _poses, _front_back_fixed?) when pose in @sided, do: {pose, false}
  defp mirrored(pose, left?, _poses, false), do: {pose, left?}
  defp mirrored(pose, _left?, _poses, true), do: {pose, false}
end
