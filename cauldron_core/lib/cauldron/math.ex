defmodule Cauldron.Math do
  @moduledoc """
  Trigonometry, exponentials, logarithms and square roots that give the same bits on
  every machine.

  Every function is computed from IEEE 754 addition, subtraction, multiplication,
  division and square root alone, which every machine rounds alike. `:math`'s `sin`,
  `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `exp`, `log` and `pow` call the
  machine's C library instead, so anything a world steps uses these.

      Cauldron.Math.sin_cos(0.5)
      #=> {0.479425538604203, 0.8775825618903728}

      Cauldron.Math.atan2(1.0, -1.0)
      #=> 2.356194490192345

  Angles are radians. `sin/1`, `cos/1` and `tan/1` are accurate to within a unit or two
  in the last place for angles below a million radians either way, and lose accuracy
  slowly past that. `atan/1`, `atan2/2`, `exp/1` and `log/1` are accurate to within a
  unit or two in the last place. `pow/2` raises to whole powers by multiplying, and to
  other powers through `exp(y * log(x))`, accurate to within about `|y * log(x)|` units
  in the last place.

  `exp/1` and `pow/2` raise `ArithmeticError` where the result is too large for a float,
  `log/1` for a number that is not positive, and `pow/2` for a negative number to a power
  that is not whole, as `:math`'s do.
  """

  import Bitwise, only: [band: 2]

  @pi 3.141592653589793
  @pi_lo 1.2246467991473532e-16
  @half_pi 1.5707963267948966

  @inverse_half_pi 6.36619772367581382433e-01
  @half_pi_1 1.57079632673412561417e+00
  @half_pi_2 6.07710050630396597660e-11
  @half_pi_3 2.02226624871116645580e-21

  @s1 -1.66666666666666324348e-01
  @s2 8.33333333332248946124e-03
  @s3 -1.98412698298579493134e-04
  @s4 2.75573137070700676789e-06
  @s5 -2.50507602534068634195e-08
  @s6 1.58969099521155010221e-10

  @c1 4.16666666666666019037e-02
  @c2 -1.38888888888741095749e-03
  @c3 2.48015872894767294178e-05
  @c4 -2.75573143513906633035e-07
  @c5 2.08757232129817482790e-09
  @c6 -1.13596475577881948265e-11

  @atan_hi {4.63647609000806093515e-01, 7.85398163397448278999e-01, 9.82793723247329054082e-01,
            1.57079632679489655800e+00}
  @atan_lo {2.26987774529616870924e-17, 3.06161699786838301793e-17, 1.39033110312309984516e-17,
            6.12323399573676603587e-17}
  @at0 3.33333333333329318027e-01
  @at1 -1.99999999998764832476e-01
  @at2 1.42857142725034663711e-01
  @at3 -1.11111104054623557880e-01
  @at4 9.09088713343650656196e-02
  @at5 -7.69187620504482999495e-02
  @at6 6.66107313738753120669e-02
  @at7 -5.83357013379057348645e-02
  @at8 4.97687799461593236017e-02
  @at9 -3.65315727442169155270e-02
  @at10 1.62858201153657823623e-02

  @ln2_hi 6.93147180369123816490e-01
  @ln2_lo 1.90821492927058770002e-10
  @inverse_ln2 1.44269504088896338700e+00
  @exp_most 7.09782712893383973096e+02
  @exp_least -7.45133219101941108420e+02
  @p1 1.66666666666666019037e-01
  @p2 -2.77777777770155933842e-03
  @p3 6.61375632143793436117e-05
  @p4 -1.65339022054652515390e-06
  @p5 4.13813679705723846039e-08

  @lg1 6.666666666666735130e-01
  @lg2 3.999999999940941908e-01
  @lg3 2.857142874366239149e-01
  @lg4 2.222219843214978396e-01
  @lg5 1.818357216161805012e-01
  @lg6 1.531383769920937332e-01
  @lg7 1.479819860511658591e-01
  @sqrt2 1.4142135623730951
  @two_54 18_014_398_509_481_984.0

  @doc "π."
  @spec pi() :: float()
  def pi, do: @pi

  @doc "The sine of `angle` radians."
  @spec sin(number()) :: float()
  def sin(angle), do: angle |> sin_cos() |> elem(0)

  @doc "The cosine of `angle` radians."
  @spec cos(number()) :: float()
  def cos(angle), do: angle |> sin_cos() |> elem(1)

  @doc "`{sine, cosine}` of `angle` radians, for the price of one."
  @spec sin_cos(number()) :: {float(), float()}
  def sin_cos(angle) do
    quarters = round(angle * @inverse_half_pi)
    rest = angle - quarters * @half_pi_1 - quarters * @half_pi_2 - quarters * @half_pi_3
    turned(Integer.mod(quarters, 4), sine_near(rest), cosine_near(rest))
  end

  @doc "The tangent of `angle` radians; raises `ArithmeticError` where the cosine is zero."
  @spec tan(number()) :: float()
  def tan(angle) do
    {sine, cosine} = sin_cos(angle)
    sine / cosine
  end

  @doc "The angle in `-π/2..π/2` whose sine is `value`, for `value` in `-1..1`."
  @spec asin(number()) :: float()
  def asin(value) when value >= -1 and value <= 1,
    do: atan2(value, sqrt((1.0 - value) * (1.0 + value)))

  @doc "The angle in `0..π` whose cosine is `value`, for `value` in `-1..1`."
  @spec acos(number()) :: float()
  def acos(value) when value >= -1 and value <= 1,
    do: atan2(sqrt((1.0 - value) * (1.0 + value)), value)

  @doc "The angle in `-π/2..π/2` whose tangent is `value`."
  @spec atan(number()) :: float()
  def atan(value) when value < 0, do: -positive_atan(-value / 1)
  def atan(value), do: positive_atan(value / 1)

  @doc """
  The angle in `-π..π` from the `+x` axis to the point `{x, y}`, as `:math.atan2/2`
  takes its arguments: `y` first. `0.0` at the origin.
  """
  @spec atan2(number(), number()) :: float()
  def atan2(y, x) when x == 0 and y == 0, do: 0.0
  def atan2(y, x) when x == 0 and y > 0, do: @half_pi
  def atan2(_y, x) when x == 0, do: -@half_pi

  def atan2(y, x) do
    angle = first_quadrant(abs(y) / 1, abs(x) / 1)

    cond do
      x > 0 and y >= 0 -> angle
      x > 0 -> -angle
      y >= 0 -> @pi - (angle - @pi_lo)
      true -> -(@pi - (angle - @pi_lo))
    end
  end

  @doc "e raised to `power`."
  @spec exp(number()) :: float()
  def exp(power) when power > @exp_most,
    do: raise(ArithmeticError, "Cauldron.Math.exp(#{power}) is too large for a float")

  def exp(power) when power < @exp_least, do: 0.0
  def exp(power) when abs(power) < 3.725290298461914e-9, do: 1.0 + power

  def exp(power) do
    halvings = round(power * @inverse_ln2)
    high = power - halvings * @ln2_hi
    low = halvings * @ln2_lo
    rest = high - low
    square = rest * rest
    tail = rest - square * (@p1 + square * (@p2 + square * (@p3 + square * (@p4 + square * @p5))))
    scaled(1.0 - (low - rest * tail / (2.0 - tail) - high), halvings)
  end

  @doc "The natural logarithm of `value`, which must be positive."
  @spec log(number()) :: float()
  def log(value) when value <= 0,
    do: raise(ArithmeticError, "Cauldron.Math.log(#{value}) has no real value")

  def log(value) do
    {mantissa, exponent} = split(value / 1)
    logarithm(mantissa - 1.0, exponent)
  end

  @doc "`base` raised to `power`."
  @spec pow(number(), number()) :: float()
  def pow(base, power) when is_integer(power), do: whole_power(base / 1, power)

  def pow(base, power) when power == trunc(power) and abs(power) < 2_147_483_648,
    do: whole_power(base / 1, trunc(power))

  def pow(base, power) when base > 0, do: exp(power * log(base))
  def pow(base, power) when base == 0 and power > 0, do: 0.0

  def pow(base, power),
    do: raise(ArithmeticError, "Cauldron.Math.pow(#{base}, #{power}) has no real value")

  @doc "The square root of `value`, which must not be negative."
  @spec sqrt(number()) :: float()
  def sqrt(value), do: :math.sqrt(value)

  @doc "The length of `{x, y}`."
  @spec hypot(number(), number()) :: float()
  def hypot(x, y), do: :math.sqrt(x * x + y * y)

  defp turned(0, sine, cosine), do: {sine, cosine}
  defp turned(1, sine, cosine), do: {cosine, -sine}
  defp turned(2, sine, cosine), do: {-sine, -cosine}
  defp turned(3, sine, cosine), do: {-cosine, sine}

  defp sine_near(angle) do
    square = angle * angle
    rest = @s2 + square * (@s3 + square * (@s4 + square * (@s5 + square * @s6)))
    angle + square * angle * (@s1 + square * rest)
  end

  defp cosine_near(angle) do
    square = angle * angle

    rest =
      square *
        (@c1 + square * (@c2 + square * (@c3 + square * (@c4 + square * (@c5 + square * @c6)))))

    half = 0.5 * square
    whole = 1.0 - half
    whole + (1.0 - whole - half + square * rest)
  end

  defp first_quadrant(y, x) when y > x, do: @half_pi - positive_atan(x / y)
  defp first_quadrant(y, x), do: positive_atan(y / x)

  defp positive_atan(value) when value >= 7.378_697_629_483_821e19, do: @half_pi
  defp positive_atan(value) when value < 1.862645149230957e-9, do: value
  defp positive_atan(value) when value < 0.4375, do: value - value * series(value)

  defp positive_atan(value) when value < 0.6875,
    do: reduced(0, (2.0 * value - 1.0) / (2.0 + value))

  defp positive_atan(value) when value < 1.1875, do: reduced(1, (value - 1.0) / (value + 1.0))

  defp positive_atan(value) when value < 2.4375,
    do: reduced(2, (value - 1.5) / (1.0 + 1.5 * value))

  defp positive_atan(value), do: reduced(3, -1.0 / value)

  defp reduced(index, value),
    do: elem(@atan_hi, index) - (value * series(value) - elem(@atan_lo, index) - value)

  defp series(value) do
    square = value * value
    fourth = square * square

    odd =
      square *
        (@at0 +
           fourth * (@at2 + fourth * (@at4 + fourth * (@at6 + fourth * (@at8 + fourth * @at10)))))

    even = fourth * (@at1 + fourth * (@at3 + fourth * (@at5 + fourth * (@at7 + fourth * @at9))))
    odd + even
  end

  defp scaled(value, halvings) when halvings > 1023,
    do: scaled(value * two_to(1023), halvings - 1023)

  defp scaled(value, halvings) when halvings < -1022,
    do: scaled(value * two_to(-1022), halvings + 1022)

  defp scaled(value, halvings), do: value * two_to(halvings)

  defp two_to(exponent) do
    <<power::float>> = <<0::1, exponent + 1023::11, 0::52>>
    power
  end

  defp split(value) do
    <<_sign::1, biased::11, fraction::52>> = <<value::float>>

    if biased == 0 do
      {mantissa, exponent} = split(value * @two_54)
      {mantissa, exponent - 54}
    else
      <<mantissa::float>> = <<0::1, 1023::11, fraction::52>>
      centered(mantissa, biased - 1023)
    end
  end

  defp centered(mantissa, exponent) when mantissa > @sqrt2, do: {mantissa * 0.5, exponent + 1}
  defp centered(mantissa, exponent), do: {mantissa, exponent}

  defp logarithm(fraction, 0) when fraction == 0, do: 0.0

  defp logarithm(fraction, exponent) do
    ratio = fraction / (2.0 + fraction)
    square = ratio * ratio
    fourth = square * square
    t1 = fourth * (@lg2 + fourth * (@lg4 + fourth * @lg6))
    t2 = square * (@lg1 + fourth * (@lg3 + fourth * (@lg5 + fourth * @lg7)))
    half_square = 0.5 * fraction * fraction

    exponent * @ln2_hi -
      (half_square - (ratio * (half_square + t2 + t1) + exponent * @ln2_lo) - fraction)
  end

  defp whole_power(base, power) when power < 0, do: 1.0 / whole_power(base, -power)
  defp whole_power(_base, 0), do: 1.0
  defp whole_power(base, power), do: squaring(base, power, 1.0)

  defp squaring(_base, 0, result), do: result

  defp squaring(base, power, result) when band(power, 1) == 1,
    do: squaring(base * base, div(power, 2), result * base)

  defp squaring(base, power, result), do: squaring(base * base, div(power, 2), result)
end
