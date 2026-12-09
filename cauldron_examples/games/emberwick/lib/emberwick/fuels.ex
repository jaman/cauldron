defmodule Emberwick.Fuels do
  @moduledoc "What the hearth burns: how much warmth each fuel gives."

  use Cauldron.Table

  column :warmth, :integer
  column :art, :art

  row :ember, warmth: 1, art: :ember
  row :kindling, warmth: 2, art: :kindling
  row :oak, warmth: 3, art: :oak
end
