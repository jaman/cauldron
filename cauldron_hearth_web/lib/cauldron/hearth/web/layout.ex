defmodule Cauldron.Hearth.Web.Layout do
  @moduledoc "The editor page's document: its theme, styles and script, around the LiveView."

  use Phoenix.Component

  @doc "The page around the editor."
  @spec root(map()) :: Phoenix.LiveView.Rendered.t()
  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="csrf-token" content={Phoenix.Controller.get_csrf_token()} />
        <title>Hearth</title>
        <link rel="stylesheet" href="/theme.css" />
        <link rel="stylesheet" href="/hearth.css" />
        <link rel="stylesheet" href="/terminal.css" />
        <script defer src="/hearth.js">
        </script>
      </head>
      <body>
        {@inner_content}
      </body>
    </html>
    """
  end

  @doc false
  def render(template, _assigns), do: Phoenix.Controller.status_message_from_template(template)
end
