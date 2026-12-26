# Assets

Finished models, exported from Blender as `.glb`. Each has a `.json` file that the mod reads with it.

| Folder | Files | What it is |
|---|---|---|
| `models/bank-wells-fargo/` | `WF.glb`, `WF_manifest.json` | bank |
| `models/home-depot/` | `HD.glb`, `HD_manifest.json` | Home Depot |
| `models/pinecrest-plaza/` | `PP.glb`, `PP_manifest.json` | shopping plaza |
| `models/apartments/` | `SA.glb`, `SA_kit.json` | apartment building parts |
| `street/` | `street_kit.glb`, `kit.json` | generic street lights, signals, signs, fences and walls. Not used by the mod yet, see its own README |
| `prompts/` | `store_models_prompt.md` | the prompt used to have the store models built |

## Using them

The mod looks for all of these together in one folder: `Defilade/mods/hometown_map/stores/`.
Copy the files there, without the subfolders, and do not rename them.

The models alone will not place themselves on a map: their positions belong to map data,
which is not in this repository.
