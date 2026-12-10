# ai-dev blender kit: pick the AMD GPU (HIP) as the Cycles compute device when it is available
# and nobody has chosen a device yet (Preferences → System → Cycles Render Devices = "None").
# Never overrides a choice and never touches .blend files: whether a scene renders on the GPU is
# still its Render Properties → Device ("GPU Compute"), or `--cycles-device HIP` on the CLI.
# Runs after the first file load (the Cycles add-on is enabled after startup scripts run).
import bpy
from bpy.app.handlers import persistent

_done = False


@persistent
def _ai_dev_pick_gpu(*_args):
    global _done
    if _done:
        return
    _done = True
    try:
        addon = bpy.context.preferences.addons.get("cycles")
        if addon is None:
            return
        prefs = addon.preferences
        if prefs.compute_device_type != "NONE":
            return
        devices = prefs.get_devices_for_type("HIP")
        gpus = [d for d in devices if d.type == "HIP"]
        if not gpus:
            return
        prefs.compute_device_type = "HIP"
        for d in devices:
            d.use = d.type == "HIP"
        print("ai-dev: Cycles compute device set to HIP:", ", ".join(d.name for d in gpus))
    except Exception as e:  # never break Blender's startup over this
        print("ai-dev: GPU auto-select skipped:", e)


def register():
    if _ai_dev_pick_gpu not in bpy.app.handlers.load_post:
        bpy.app.handlers.load_post.append(_ai_dev_pick_gpu)


def unregister():
    if _ai_dev_pick_gpu in bpy.app.handlers.load_post:
        bpy.app.handlers.load_post.remove(_ai_dev_pick_gpu)
