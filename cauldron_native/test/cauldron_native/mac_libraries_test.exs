defmodule CauldronNative.Build.MacLibrariesTest do
  use ExUnit.Case, async: true

  alias CauldronNative.Build.MacLibraries

  @otool """
  Load command 3
            cmd LC_ID_DYLIB
        cmdsize 112
           name /Users/me/app/_build/macos_prod/lib/riddle_kernels/priv/libriddle_kernels_emlx.so (offset 24)
  Load command 12
            cmd LC_LOAD_DYLIB
        cmdsize 48
           name @rpath/libmlx.dylib (offset 24)
  Load command 13
            cmd LC_LOAD_DYLIB
        cmdsize 56
           name /usr/lib/libc++.1.dylib (offset 24)
  Load command 16
            cmd LC_RPATH
        cmdsize 56
           path @loader_path/../../emlx/priv/mlx/lib (offset 12)
  Load command 17
            cmd LC_RPATH
        cmdsize 104
           path /Users/me/app/_build/macos_prod/lib/emlx/priv/mlx/lib (offset 12)
  """

  test "otool output reads into the install name, the loaded libraries and the search paths" do
    assert MacLibraries.parse(@otool) == %{
             id:
               "/Users/me/app/_build/macos_prod/lib/riddle_kernels/priv/libriddle_kernels_emlx.so",
             dependencies: ["@rpath/libmlx.dylib", "/usr/lib/libc++.1.dylib"],
             rpaths: [
               "@loader_path/../../emlx/priv/mlx/lib",
               "/Users/me/app/_build/macos_prod/lib/emlx/priv/mlx/lib"
             ]
           }
  end

  test "a library loads what it needs from its versioned release folders, not from the build machine" do
    plugin = "/r/lib/riddle_kernels-0.1.0/priv/libriddle_kernels_emlx.so"
    mlx = "/r/lib/emlx-0.5.0/priv/mlx/lib/libmlx.dylib"

    assert MacLibraries.changes(plugin, MacLibraries.parse(@otool), [plugin, mlx]) == [
             "-id",
             "@rpath/libriddle_kernels_emlx.so",
             "-delete_rpath",
             "/Users/me/app/_build/macos_prod/lib/emlx/priv/mlx/lib",
             "-add_rpath",
             "@loader_path/../../emlx-0.5.0/priv/mlx/lib"
           ]
  end

  test "a library already set up the way the app needs it is left alone" do
    mlx = "/r/lib/emlx-0.5.0/priv/mlx/lib/libmlx.dylib"
    jaccl = "/r/lib/emlx-0.5.0/priv/mlx/lib/libjaccl.dylib"

    commands = %{
      id: "@rpath/libmlx.dylib",
      dependencies: ["@rpath/libjaccl.dylib"],
      rpaths: ["@loader_path"]
    }

    assert MacLibraries.changes(mlx, commands, [mlx, jaccl]) == []
  end
end
