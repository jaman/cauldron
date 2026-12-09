defmodule CauldronGPU.IdleDedupTest do
  use ExUnit.Case

  alias Cauldron3D.Scene.{Camera, Environment, Light}

  test "identical no-op submits do not draw redundant GPU frames while real changes draw immediately" do
    {:ok, gpu} = CauldronGPU.open(window: false, width: 320, height: 180)

    try do
      assert {320, 180} == CauldronGPU.window_size(gpu)

      cam = %Camera{position: {0.0, 1.0, 4.0}, snap: true}
      env = %Environment{}
      light = {:light, 1, %Light{kind: :directional, direction: {-0.4, -1.0, -0.3}}}

      :ok = CauldronGPU.submit(gpu, [{:effects, [:upscaling]}, cam, env, light])
      {:ok, _frame} = CauldronGPU.capture(gpu)
      Process.sleep(40)
      before_noops = CauldronGPU.frames(gpu)

      for _ <- 1..30 do
        :ok = CauldronGPU.submit(gpu, [{:effects, [:upscaling]}, cam, env, light])
      end

      Process.sleep(60)
      assert CauldronGPU.frames(gpu) == before_noops

      :ok = CauldronGPU.submit(gpu, [%Camera{position: {0.5, 1.0, 4.0}, snap: true}])
      Process.sleep(60)
      assert CauldronGPU.frames(gpu) == before_noops + 1

      :ok = CauldronGPU.resize(gpu, 640, 360)
      assert {640, 360} == CauldronGPU.window_size(gpu)
    after
      CauldronGPU.close(gpu)
    end
  end
end
