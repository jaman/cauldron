defmodule Cauldron2D.Physics.Arbiter do
  @moduledoc """
  The contacts between two bodies of `Cauldron2D.Physics` and the impulses that keep them
  apart: a normal impulse that lets them close no more than the gap between them, a
  friction impulse along the surface, each held for the next step so a stack settles; a
  bounce by their restitution once they meet; and a correction that pushes overlapping
  bodies apart, moving them without changing their velocities.

  Velocities, and corrections, are maps of body id to `{velocity, spin}`; every function
  takes and gives one.
  """

  alias Cauldron2D.Physics.Body

  @type t :: %{
          a: term(),
          b: term(),
          friction: float(),
          restitution: float(),
          contacts: [map()]
        }

  @correction 0.2
  @bounce_speed 1.0

  @doc "The arbiter of bodies `a` and `b` with `contacts`, carrying over the impulses of `before`'s contacts that have the same features."
  @spec new(Body.t(), Body.t(), [map()], t() | nil) :: t()
  def new(a, b, contacts, before) do
    kept = if before, do: Map.new(before.contacts, &{&1.feature, &1}), else: %{}

    %{
      a: a.id,
      b: b.id,
      friction: :math.sqrt(a.friction * b.friction),
      restitution: max(a.restitution, b.restitution),
      contacts:
        Enum.map(contacts, fn contact ->
          old = Map.get(kept, contact.feature, %{})
          Map.merge(contact, %{pn: Map.get(old, :pn, 0.0), pt: Map.get(old, :pt, 0.0), pc: 0.0})
        end)
    }
  end

  @doc "Before the impulses are applied: each contact's masses and target speed, and last step's impulses applied again."
  @spec prepare(t(), %{term() => Body.t()}, map(), float(), float()) :: {t(), map()}
  def prepare(arbiter, bodies, velocities, inverse_dt, slop) do
    a = Map.fetch!(bodies, arbiter.a)
    b = Map.fetch!(bodies, arbiter.b)

    {contacts, velocities} =
      Enum.map_reduce(arbiter.contacts, velocities, fn contact, velocities ->
        contact = prepared(contact, a, b, arbiter, velocities, inverse_dt, slop)

        impulse =
          add(scale(contact.normal, contact.pn), scale(tangent(contact.normal), contact.pt))

        {contact, push(velocities, a, b, contact, impulse)}
      end)

    {%{arbiter | contacts: contacts}, velocities}
  end

  @doc "One pass of the normal and friction impulses."
  @spec apply_impulses(t(), %{term() => Body.t()}, map()) :: {t(), map()}
  def apply_impulses(arbiter, bodies, velocities) do
    a = Map.fetch!(bodies, arbiter.a)
    b = Map.fetch!(bodies, arbiter.b)

    {contacts, velocities} =
      Enum.map_reduce(arbiter.contacts, velocities, fn contact, velocities ->
        {contact, velocities} = normal_impulse(contact, a, b, velocities)
        friction_impulse(contact, a, b, arbiter.friction, velocities)
      end)

    {%{arbiter | contacts: contacts}, velocities}
  end

  @doc "The bounce: each contact that met at more than a walking pace and pushed this step leaves at its restitution of the speed it met at."
  @spec bounce(t(), %{term() => Body.t()}, map()) :: {t(), map()}
  def bounce(%{restitution: restitution} = arbiter, _bodies, velocities) when restitution == 0,
    do: {arbiter, velocities}

  def bounce(arbiter, bodies, velocities) do
    a = Map.fetch!(bodies, arbiter.a)
    b = Map.fetch!(bodies, arbiter.b)

    {contacts, velocities} =
      Enum.map_reduce(arbiter.contacts, velocities, fn contact, velocities ->
        if contact.approach < -@bounce_speed and contact.pn > 0 do
          vn = dot(relative(velocities, a, b, contact.r1, contact.r2), contact.normal)
          change = contact.mass_normal * (-vn - arbiter.restitution * contact.approach)
          total = max(contact.pn + change, 0.0)
          impulse = scale(contact.normal, total - contact.pn)
          {%{contact | pn: total}, push(velocities, a, b, contact, impulse)}
        else
          {contact, velocities}
        end
      end)

    {%{arbiter | contacts: contacts}, velocities}
  end

  @doc "One pass of the correction that pushes overlapping bodies apart, on `corrections` rather than velocities."
  @spec separate(t(), %{term() => Body.t()}, map()) :: {t(), map()}
  def separate(arbiter, bodies, corrections) do
    a = Map.fetch!(bodies, arbiter.a)
    b = Map.fetch!(bodies, arbiter.b)

    {contacts, corrections} =
      Enum.map_reduce(arbiter.contacts, corrections, fn
        %{correction: correction} = contact, corrections when correction > 0 ->
          vn = dot(relative(corrections, a, b, contact.r1, contact.r2), contact.normal)
          total = max(contact.pc + contact.mass_normal * (-vn + correction), 0.0)
          impulse = scale(contact.normal, total - contact.pc)
          {%{contact | pc: total}, push(corrections, a, b, contact, impulse)}

        contact, corrections ->
          {contact, corrections}
      end)

    {%{arbiter | contacts: contacts}, corrections}
  end

  defp prepared(contact, a, b, _arbiter, velocities, inverse_dt, slop) do
    r1 = sub(contact.point, a.position)
    r2 = sub(contact.point, b.position)
    normal = contact.normal
    tangent = tangent(normal)
    rn1 = dot(r1, normal)
    rn2 = dot(r2, normal)
    rt1 = dot(r1, tangent)
    rt2 = dot(r2, tangent)

    k_normal =
      a.inverse_mass + b.inverse_mass + a.inverse_inertia * (dot(r1, r1) - rn1 * rn1) +
        b.inverse_inertia * (dot(r2, r2) - rn2 * rn2)

    k_tangent =
      a.inverse_mass + b.inverse_mass + a.inverse_inertia * (dot(r1, r1) - rt1 * rt1) +
        b.inverse_inertia * (dot(r2, r2) - rt2 * rt2)

    Map.merge(contact, %{
      r1: r1,
      r2: r2,
      mass_normal: if(k_normal > 0, do: 1.0 / k_normal, else: 0.0),
      mass_tangent: if(k_tangent > 0, do: 1.0 / k_tangent, else: 0.0),
      approach: dot(relative(velocities, a, b, r1, r2), normal),
      closing: -max(contact.separation, 0.0) * inverse_dt,
      correction: -@correction * inverse_dt * min(0.0, contact.separation + slop),
      pc: 0.0
    })
  end

  defp normal_impulse(contact, a, b, velocities) do
    vn = dot(relative(velocities, a, b, contact.r1, contact.r2), contact.normal)
    change = contact.mass_normal * (-vn + contact.closing)
    total = max(contact.pn + change, 0.0)
    impulse = scale(contact.normal, total - contact.pn)
    {%{contact | pn: total}, push(velocities, a, b, contact, impulse)}
  end

  defp friction_impulse(contact, a, b, friction, velocities) do
    tangent = tangent(contact.normal)
    vt = dot(relative(velocities, a, b, contact.r1, contact.r2), tangent)
    limit = friction * contact.pn
    total = (contact.pt + contact.mass_tangent * -vt) |> max(-limit) |> min(limit)
    impulse = scale(tangent, total - contact.pt)
    {%{contact | pt: total}, push(velocities, a, b, contact, impulse)}
  end

  @doc false
  def relative(velocities, a, b, r1, r2) do
    {va, wa} = Map.fetch!(velocities, a.id)
    {vb, wb} = Map.fetch!(velocities, b.id)
    sub(add(vb, spin_cross(wb, r2)), add(va, spin_cross(wa, r1)))
  end

  @doc false
  def push(velocities, a, b, %{r1: r1, r2: r2}, impulse) do
    velocities
    |> Map.update!(a.id, fn {v, w} ->
      {sub(v, scale(impulse, a.inverse_mass)), w - a.inverse_inertia * cross(r1, impulse)}
    end)
    |> Map.update!(b.id, fn {v, w} ->
      {add(v, scale(impulse, b.inverse_mass)), w + b.inverse_inertia * cross(r2, impulse)}
    end)
  end

  defp tangent({x, y}), do: {y, -x}
  defp spin_cross(w, {x, y}), do: {-w * y, w * x}
  defp cross({a, b}, {c, d}), do: a * d - b * c
  defp add({a, b}, {c, d}), do: {a + c, b + d}
  defp sub({a, b}, {c, d}), do: {a - c, b - d}
  defp scale({a, b}, s), do: {a * s, b * s}
  defp dot({a, b}, {c, d}), do: a * c + b * d
end
