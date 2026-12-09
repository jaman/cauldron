defmodule Cauldron.Hearth.Read do
  @moduledoc """
  What each panel shows of a module, read from its source (`Cauldron.Hearth.Source`)
  and from the game as it is loaded: a scene's tiles, things, points and zones; a rules
  module's rules as rows; a kind's properties and abilities; and the palette a rule can
  call, with each entry's documentation.

  Places are in tiles. Element ids are the source's (`Cauldron.Hearth.Element`), so an
  edit made from a panel names what it changes.
  """

  alias Cauldron.Abilities
  alias Cauldron.Hearth.Element
  alias Cauldron.Hearth.Source.Definition
  alias Cauldron.Project.{Assets, Declare}
  alias Cauldron.Rules.Build
  alias Cauldron2D.Atlas

  @doc """
  A scene module for the viewport: `size` in tiles, the art's `tile` in pixels, each
  tile layer as rows of atlas names, and each thing, point and zone with its place and,
  for things, the picture to draw (an atlas name, its size in pixels and where its top
  left corner falls, in tiles).
  """
  @spec scene(Definition.t(), module()) :: map()
  def scene(%Definition{} = definition, project) do
    assets = assets(project)
    elements = Element.flatten(definition.elements)
    {width, height} = value_of(elements, :size, {32, 24})

    %{
      module: inspect(definition.name),
      size: [width, height],
      tile: assets && assets.tile,
      layers: for(element <- elements, element.call == :tiles, do: tiles(element)),
      things:
        for(
          element <- elements,
          element.call == :thing,
          thing = thing(element, assets),
          do: thing
        ),
      points: for(element <- elements, element.call == :point, point = point(element), do: point),
      zones: for(element <- elements, element.call == :zone, zone = zone(element), do: zone),
      kinds: kinds(project)
    }
  end

  @doc "The rules of a rules module (or a kind's own rules) as rows: each rule's name and its statements, each with what it is and its palette entry's first sentence."
  @spec rules(Definition.t(), module() | nil) :: [map()]
  def rules(%Definition{} = definition, project) do
    sentences = sentences(definition, project)

    for %Element{call: :rule} = rule <- definition.elements do
      %{
        id: rule.id,
        name: Element.arg_value(rule, 0, rule.args |> List.first() |> then(&(&1 && &1.text))),
        line: rule.line,
        statements: Enum.map(rule.block || [], &statement(&1, sentences))
      }
    end
  end

  @doc """
  A kind module's declarations: its look, layers, properties, abilities, and every other
  statement. Each ability carries its `settings` as the ability declares them: `key`,
  `type` (as code), `text` (the value written in the kind, else the default, as code),
  `written?`, and for a `{:number, low, high}` setting its `range` and numeric `value`;
  and `opts`, the options written that the ability does not declare.
  """
  @spec kind(Definition.t()) :: map()
  def kind(%Definition{} = definition) do
    elements = definition.elements

    %{
      look: Enum.find_value(elements, &(&1.call == :look && Element.arg_value(&1, 0))),
      properties:
        for %Element{call: :property} = element <- elements do
          %{
            id: element.id,
            name: Element.arg_value(element, 0),
            type: element.args |> Enum.at(1) |> text(),
            default: element.args |> Enum.at(2) |> text()
          }
        end,
      abilities:
        for %Element{call: :ability} = element <- elements do
          settings = declared_settings(Element.arg_value(element, 0), element)
          declared = MapSet.new(settings, & &1.key)

          %{
            id: element.id,
            module: element.args |> List.first() |> text(),
            settings: settings,
            opts:
              for(
                opt <- element.opts,
                not MapSet.member?(declared, opt.key),
                do: %{key: opt.key, text: opt.text}
              )
          }
        end,
      others:
        for element <- elements,
            element.call not in [:property, :ability, :use, :alias, :@, nil] do
          %{id: element.id, call: element.call, text: element.text}
        end
    }
  end

  defp declared_settings(module, element) when is_atom(module) and module != nil do
    if Code.ensure_loaded?(module) and function_exported?(module, :settings, 0),
      do: Enum.map(module.settings(), &setting(&1, element)),
      else: []
  end

  defp declared_settings(_module, _element), do: []

  defp setting({key, type, default}, element) do
    written = Element.opt(element, key)
    value = if written, do: Element.opt_value(element, key), else: default

    %{
      key: key,
      type: inspect(type),
      text: if(written, do: written.text, else: inspect(default)),
      written?: written != nil,
      range: range(type),
      value: if(is_number(value), do: value)
    }
  end

  defp range({:number, low, high}), do: {low, high}
  defp range(_type), do: nil

  @doc "The palette entries a rule in `definition` can call: name, arity, kind, the module, and its documentation's first sentence."
  @spec palette(Definition.t(), module() | nil) :: [map()]
  def palette(%Definition{} = definition, _project) do
    modules =
      Build.built_in() ++ Abilities.palettes() ++ Keyword.get(definition.use_opts, :palettes, [])

    for module <- Enum.uniq(modules),
        Code.ensure_loaded?(module),
        function_exported?(module, :__palette__, 0),
        docs = docs(module),
        {name, arity, kind} <- module.__palette__() do
      {doc, template} = Map.get(docs, name, {"", Atom.to_string(name)})

      %{
        name: name,
        arity: arity,
        kind: kind,
        module: inspect(module),
        doc: doc,
        template: template
      }
    end
    |> Enum.uniq_by(&{&1.name, &1.arity})
    |> Enum.sort_by(&{&1.kind, &1.name})
  end

  defp sentences(definition, project),
    do: Map.new(palette(definition, project), &{&1.name, &1.doc})

  defp statement(element, sentences) do
    %{
      id: element.id,
      call: element.call,
      text: element.text,
      line: element.line,
      role: role(element.call),
      sentence: Map.get(sentences, element.call, "")
    }
  end

  defp role(:on), do: :trigger
  defp role(:where), do: :filter
  defp role(:otherwise), do: :otherwise
  defp role(:<-), do: :generator
  defp role(:=), do: :bind
  defp role(_call), do: :action

  defp docs(module) do
    case Code.fetch_docs(module) do
      {:docs_v1, _, _, _, _, _, entries} ->
        for {{:function, name, _arity}, _anno, signature, %{"en" => doc}, _meta} <- entries,
            into: %{},
            do: {name, {first_sentence(doc), template(name, signature)}}

      _other ->
        %{}
    end
  end

  defp template(name, [signature | _rest]) do
    arguments =
      case Regex.run(~r/\((.*)\)/s, signature) do
        [_whole, inside] ->
          inside
          |> String.split(",")
          |> Enum.map(&(&1 |> String.split("\\\\") |> hd() |> String.trim()))
          |> Enum.reject(&(&1 in ["", "world"] or String.starts_with?(&1, "opts")))

        nil ->
          []
      end

    Enum.join([Atom.to_string(name) | [Enum.join(arguments, ", ")]], " ") |> String.trim()
  end

  defp template(name, _signature), do: Atom.to_string(name)

  defp first_sentence(doc),
    do: doc |> String.split(~r/\n\n|(?<=\.)\s/, parts: 2) |> hd() |> String.replace("\n", " ")

  defp text(nil), do: nil
  defp text(arg), do: arg.text

  defp value_of(elements, call, default) do
    Enum.find_value(elements, default, &(&1.call == call && Element.arg_value(&1, 0)))
  end

  defp tiles(element) do
    set = Element.arg_value(element, 0)
    legend = Element.opt_value(element, :legend, [])
    map = Element.opt_value(element, :map, "")

    names =
      Map.new(legend, fn {key, entry} -> {Atom.to_string(key), legend_entry(set, entry)} end)

    %{
      id: element.id,
      set: inspect(set),
      legend: for({key, tile} <- names, do: Map.put(tile, :key, key)) |> Enum.sort_by(& &1.key),
      rows: Cauldron.Scene.map_rows(map)
    }
  end

  defp legend_entry(set, {tile, kind, _fields}),
    do: %{name: tile, atlas: tile && inspect({set, tile}), thing: inspect(kind)}

  defp legend_entry(set, tile), do: %{name: tile, atlas: inspect({set, tile}), thing: nil}

  defp thing(element, assets) do
    kind = Element.arg_value(element, 0)

    case Element.opt_value(element, :at) do
      {x, y} when is_number(x) and is_number(y) ->
        %{
          id: element.id,
          kind: kind && inspect(kind),
          name: kind && kind |> Module.split() |> List.last(),
          at: [x, y],
          line: element.line,
          picture: picture(kind, {x, y}, assets)
        }

      _other ->
        nil
    end
  end

  defp point(element) do
    case {Element.arg_value(element, 0), Element.arg_value(element, 1)} do
      {name, {x, y}} when is_number(x) and is_number(y) ->
        %{id: element.id, name: to_string(name), at: [x, y], line: element.line}

      _other ->
        nil
    end
  end

  defp zone(element) do
    case Element.opt_value(element, :box) do
      {x1, y1, x2, y2} ->
        %{
          id: element.id,
          name: zone_name(Element.arg_value(element, 0)),
          box: [x1, y1, x2, y2],
          line: element.line
        }

      _other ->
        nil
    end
  end

  defp zone_name(name) when is_atom(name) and name != nil do
    case Atom.to_string(name) do
      "Elixir." <> _module -> name |> Module.split() |> List.last()
      text -> text
    end
  end

  defp zone_name(name), do: inspect(name)

  defp assets(nil), do: nil

  defp assets(project) do
    Assets.get(project)
  rescue
    _error -> nil
  end

  defp kinds(nil), do: []

  defp kinds(project) do
    app = project.__cauldron__(:project).app
    {:ok, modules} = :application.get_key(app, :modules)

    for module <- modules, Declare.is?(module, :kind) do
      %{
        kind: inspect(module),
        name: module |> Module.split() |> List.last(),
        picture: picture(module, {0.0, 0.0}, assets(project))
      }
    end
    |> Enum.sort_by(& &1.name)
  end

  defp picture(_kind, _at, nil), do: nil

  defp picture(kind, {x, y}, assets) do
    with true <- is_atom(kind) and kind != nil and Code.ensure_loaded?(kind),
         true <- function_exported?(kind, :__cauldron__, 1),
         %{look: %{art: art}} when art != nil <- kind.__cauldron__(:kind),
         %{} = drawn <- Map.get(assets.arts, art),
         {picture, origin} <- first_frame(drawn, Map.get(assets.firsts, art)) do
      key = Cauldron2D.Art.key(art, picture)
      atlas = Atlas.fetch(assets.atlas)
      {width, height} = Atlas.entry(atlas, key).size
      {ox, oy} = origin
      tile = assets.tile

      %{
        atlas: inspect(key),
        size: [width, height],
        corner: [x - (ox + (tile - width) / 2) / tile, y - (oy + tile - height) / tile]
      }
    else
      _other -> nil
    end
  rescue
    _error -> nil
  end

  defp first_frame(art, animation) do
    case Map.get(art.animations, animation) do
      %{frames: [frame | _rest]} -> {frame.picture, frame.origin}
      _other -> nil
    end
  end
end
