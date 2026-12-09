defmodule Cauldron3D.Scene.RigsAndPickTest do
  use ExUnit.Case, async: true

  alias Cauldron3D.Scene.{
    Camera,
    CameraRig,
    Capabilities,
    Director,
    Environment,
    Light,
    LightRig,
    Pick,
    Profile,
    Quat,
    Transform
  }

  defmodule RecordingTarget do
    defstruct [:pid, capabilities: %Capabilities{ray_tracing: true, upscaling: true}]

    defimpl Cauldron3D.Scene.Target do
      def submit(%{pid: pid}, changes) do
        send(pid, {:submitted, changes})
        :ok
      end

      def mesh(_t, _m), do: :ok
      def texture(_t, _tex), do: :ok
      def canvas(_t, _c), do: :ok
      def material(_t, _m), do: :ok
      def scatter(_t, _s), do: :ok
      def release(_t, _h), do: :ok
      def capabilities(%{capabilities: caps}), do: caps
    end
  end

  describe "Quat helpers" do
    test "look_at points -Z toward target and slerp interpolates cleanly" do
      rot = Quat.look_at({0.0, 2.0, 4.0}, {0.0, 0.0, 0.0})
      {fx, fy, fz} = Quat.rotate(rot, {0.0, 0.0, -1.0})
      assert_in_delta fx, 0.0, 1.0e-5
      assert fy < -0.4
      assert fz < -0.8

      half = Quat.slerp(Quat.identity(), Quat.axis_angle({0, 1, 0}, :math.pi() / 2), 0.5)
      {rx, _ry, rz} = Quat.rotate(half, {0.0, 0.0, -1.0})
      assert_in_delta rx, -:math.sin(:math.pi() / 4), 1.0e-4
      assert_in_delta rz, -:math.cos(:math.pi() / 4), 1.0e-4
    end
  end

  describe "Pick" do
    test "casts screen center ray down -Z and picks closest sphere, AABB, and OBB" do
      cam = %Camera{position: {0.0, 0.0, 5.0}, rotation: Quat.identity(), fov_y: :math.pi() / 2}
      ray = Pick.screen_ray(cam, 1000, 1000, {500, 500})
      assert ray.origin == {0.0, 0.0, 5.0}
      {dx, dy, dz} = ray.direction
      assert_in_delta dx, 0.0, 1.0e-6
      assert_in_delta dy, 0.0, 1.0e-6
      assert_in_delta dz, -1.0, 1.0e-6

      colliders = [
        {:sphere, :far_orb, {0.0, 0.0, -4.0}, 1.0},
        {:aabb, :mid_box, {-0.5, -0.5, -1.5}, {0.5, 0.5, -0.5}},
        {:obb, :near_dial, Transform.new(position: {0.0, 0.0, 1.0}), {0.4, 0.4, 0.2}}
      ]

      assert {:ok, %{id: :near_dial, t: t}} = Pick.pick(ray, colliders)
      assert_in_delta t, 3.8, 1.0e-4

      off_ray = Pick.screen_ray(cam, 1000, 1000, {50, 50})
      assert Pick.pick(off_ray, colliders) == :miss
    end

    test "computes rotary dial angles and linear axis drag projections" do
      cam = %Camera{position: {0.0, 0.0, 4.0}, rotation: Quat.identity(), fov_y: :math.pi() / 2}
      dial = Transform.new(position: {0.0, 0.0, 0.0})

      right_ray = Pick.screen_ray(cam, 800, 800, {600, 400})
      top_ray = Pick.screen_ray(cam, 800, 800, {400, 200})

      assert {:ok, a0} = Pick.rotary_angle(right_ray, dial)
      assert {:ok, a1} = Pick.rotary_angle(top_ray, dial)
      assert_in_delta a0, 0.0, 1.0e-5
      assert_in_delta a1, :math.pi() / 2, 1.0e-5
      assert_in_delta Pick.angle_delta(a0, a1), :math.pi() / 2, 1.0e-5

      assert {:ok, drag_up} =
               Pick.axis_drag(top_ray, {0.0, 0.0, 0.0}, {0.0, 1.0, 0.0}, {0.0, 0.0, 1.0})

      assert drag_up > 1.5
    end
  end

  describe "CameraRig" do
    test "damps toward targets, applies orbit/dolly/trauma, and settles to idle" do
      rig = CameraRig.new(position: {0.0, 2.0, 5.0}, look_at: {0.0, 0.0, 0.0})
      assert CameraRig.camera(rig).snap == true

      moving =
        rig
        |> CameraRig.set_target(position: {2.0, 3.0, 4.0}, look_at: {0.0, 0.5, 0.0}, fov_y: 0.65)
        |> CameraRig.add_trauma(0.5)

      refute CameraRig.idle?(moving)

      settled = Enum.reduce(1..120, moving, fn _, acc -> CameraRig.step(acc, 1 / 30) end)
      assert CameraRig.idle?(settled)
      cam = CameraRig.camera(settled)
      {px, py, pz} = cam.position
      assert_in_delta px, 2.0, 1.0e-3
      assert_in_delta py, 3.0, 1.0e-3
      assert_in_delta pz, 4.0, 1.0e-3
      assert_in_delta cam.fov_y, 0.65, 1.0e-3

      orbited = CameraRig.orbit(settled, {0.0, 0.5, 0.0}, 0.4, 0.1)
      refute orbited.target_position == settled.target_position
    end
  end

  describe "LightRig" do
    test "interpolates moods, applies flicker, and decays transient pulses" do
      day_env = %Environment{ambient: {0.25, 0.22, 0.20}, exposure: 1.1, fog_density: 0.01}
      night_env = %Environment{ambient: {0.05, 0.07, 0.14}, exposure: 0.85, fog_density: 0.03}
      candle = %Light{kind: :point, color: {1.0, 0.72, 0.35}, intensity: 2.0, range: 6.0}

      rig =
        LightRig.new(day_env, %{1 => candle})
        |> LightRig.set_flicker(1, amplitude: 0.15, speed: 8.0)
        |> LightRig.transition(night_env, %{1 => %{candle | intensity: 0.8}}, speed: 4.0)
        |> LightRig.pulse(99, intensity: 6.0, duration: 0.25)

      refute LightRig.idle?(rig)
      stepped = LightRig.step(rig, 0.1)
      changes = LightRig.changes(stepped)
      assert [%Environment{} = env | lights] = changes
      assert env.exposure < 1.1 and env.exposure > 0.85
      assert Enum.any?(lights, fn {:light, id, _} -> id == 99 end)

      after_pulse = Enum.reduce(1..30, stepped, fn _, acc -> LightRig.step(acc, 0.05) end)
      refute Enum.any?(LightRig.changes(after_pulse), &match?({:light, 99, _}, &1))
      refute LightRig.idle?(after_pulse)

      paused = LightRig.set_flicker_enabled(after_pulse, false)
      settled = Enum.reduce(1..60, paused, fn _, acc -> LightRig.step(acc, 0.05) end)
      assert LightRig.idle?(settled)
      assert LightRig.step(settled, 0.05) == settled

      [_env, {:light, 1, steady_light}] = LightRig.changes(settled)
      assert_in_delta steady_light.intensity, 0.8, 1.0e-3

      resumed = LightRig.set_flicker_enabled(settled, true)
      refute LightRig.idle?(resumed)
    end
  end

  describe "Profile" do
    test "filters preset effects against target capabilities" do
      full = %Capabilities{ray_tracing: true, upscaling: true, frame_generation: true}
      no_rt = %Capabilities{ray_tracing: false, upscaling: true, frame_generation: false}

      assert {:effects, [:upscaling]} == Profile.effects(:companion_mobile, full)

      assert {:effects, [:ray_traced_shadows, :ray_traced_ambient_occlusion, :upscaling]} ==
               Profile.effects(:tabletop, full)

      assert {:effects, [:upscaling]} == Profile.effects(:tabletop, no_rt)

      assert {:effects, [:ray_traced_shadows, :upscaling, :frame_generation]} ==
               Profile.effects(:action, full)
    end
  end

  describe "Director" do
    test "mounts settled, skips no-op submits while idle, and schedules ticks only while active" do
      target = %RecordingTarget{pid: self()}
      cam = CameraRig.new(position: {0.0, 2.0, 4.0}, look_at: {0.0, 0.0, 0.0})
      lights = LightRig.new(%Environment{}, %{1 => %Light{kind: :point, intensity: 2.0}})

      director = Director.new(target, camera_rig: cam, light_rig: lights, profile: :tabletop)
      {director, mount_ops} = Director.mount_changes(director)

      assert [{:effects, [:ray_traced_shadows, :ray_traced_ambient_occlusion, :upscaling]} | _] =
               mount_ops

      assert Director.idle?(director)

      {director, :idle} = Director.step(director, 0.033)
      refute_received {:submitted, _}

      assert Director.ensure_tick(director, false, msg: :idle_tick) == director
      refute director.ticking?

      moving =
        director
        |> Director.set_camera(position: {1.0, 2.0, 4.0}, look_at: {0.0, 0.0, 0.0})
        |> Director.ensure_tick(false, msg: :active_tick)

      assert moving.ticking?
      refute Director.idle?(moving)
      assert_receive :active_tick, 200
      refute_received :idle_tick

      {stepped, :active} = Director.step(moving, 0.033)
      refute stepped.ticking?
      assert_received {:submitted, [%Camera{}]}
    end
  end
end
