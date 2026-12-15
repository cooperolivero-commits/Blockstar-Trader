BLOCKSTAR TRADER (Godot edition)

Open this folder in Godot 4.8 and press F5 (or the Play button, top right) to run it.

Everything (planets, cities, people, ships, outfits, sounds and music) is generated in code
under scripts/:
  d.gd        data tables (ships, goods, planets, factions, jobs) and helpers
  vox.gd      voxel mesher and every model: people, outfits, helmets, ships, props, skimmer
  game.gd     galaxy generation, player state, economy, jobs, karma, saving (autoload "Game")
  sfx.gd      retro sound effects and three original synth songs (autoload "Sfx")
  main.gd     camera, lighting, modes, input, transitions
  space.gd    space flight, combat, AI, missiles, flares, random events, landing, jumps
  surface.gd  cities, walking, skimmer, NPCs, guards, jobs in the world, ground combat
  ui.gd       HUD, radar, maps, shops, tailor, help, settings, menus
  net.gd      online co-op: hosting, joining and network messages (autoload "Net")
  coop.gd     co-op: shows the other players and sends your position

Co-op: press Co-op on the title screen. See COOP.md for the free Tailscale setup.

Press H (or D-pad up) in game for the controls of whatever you are doing.
Saves go to %APPDATA%\Godot\app_userdata\Blockstar Trader\save.json
