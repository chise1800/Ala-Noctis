# Ala Noctis — Unity port (migration preview)

Source: Godot v0.1.19, commit 7ba4a02df9c6219f8dc25aab0de5189a53df14de, feature/arthur-room-animations. Godot remains untouched. Target: Unity 6.0 LTS (6000.0.85f1), Windows x64.

## Open in Unity
1. Download or clone the **port/unity** branch including the original art/audio/fonts/cinematics folders.
2. Install Python 3.11+ and Unity 6.0 LTS via Unity Hub (Windows Build Support).
3. From the repository root run:
   ```powershell
   py -m pip install -r Unity/Tools/requirements.txt
   py Unity/Tools/import_godot.py
   ```
4. Unity Hub → Add project from disk → select **Unity** (not the repository root).
5. Wait for asset import. The launch scene is created automatically, or choose Ala Noctis → Create launch scene. Open Assets/Scenes/AlaNoctis.unity and press Play.
6. Build via Ala Noctis → Build Windows x64.

The conversion preserves source image paths, layered transforms, crop regions, scene instances, glyph baselines, original source audio and video. Unity uses a C# data-driven runtime, not a Godot process. Scene graph and flow are editable JSON generated from the original scenes, rather than individually authored Unity scenes. Generated resources are not tracked to avoid duplicating the original binary media.

## Validation / limitations
This is a migration preview, not a verified release. The authoring environment does not have Unity installed or a full local checkout. Run the import and compilation and compare against Godot's verify.gd before replacing the Godot build. Curtain and nightmare shaders have Unity equivalents; shader and interaction parity, precise text and scene layout, audio timing, and all game routes require in-editor validation.
