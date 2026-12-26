import json, os, subprocess, sys
root = sys.argv[1]; R = {}
for r in map(json.loads, open(f"{root}/loops.jsonl")): R[r["name"]] = r
def label(text, path):
    js = '''ObjC.import("AppKit");const w=960,h=48;const rep=$.NSBitmapImageRep.alloc.initWithBitmapDataPlanesPixelsWidePixelsHighBitsPerSampleSamplesPerPixelHasAlphaIsPlanarColorSpaceNameBytesPerRowBitsPerPixel(null,w,h,8,4,true,false,$.NSCalibratedRGBColorSpace,0,0);
$.NSGraphicsContext.saveGraphicsState;$.NSGraphicsContext.setCurrentContext($.NSGraphicsContext.graphicsContextWithBitmapImageRep(rep));$.NSColor.blackColor.set;$.NSRectFill($.NSMakeRect(0,0,w,h));
const a=$.NSMutableDictionary.alloc.init;a.setObjectForKey($.NSFont.systemFontOfSize(24),$.NSFontAttributeName);a.setObjectForKey($.NSColor.whiteColor,$.NSForegroundColorAttributeName);
$(%s).drawAtPointWithAttributes($.NSMakePoint(16,9),a);$.NSGraphicsContext.restoreGraphicsState;rep.representationUsingTypeProperties(4,$.NSDictionary.dictionary).writeToFileAtomically(%s,true);''' % (json.dumps(text), json.dumps(path))
    subprocess.run(["osascript", "-l", "JavaScript", "-e", js], check=True, capture_output=True)
for name, text in (("filmmain", "Before (main), 1/6 speed"), ("filmfix", "After, 1/6 speed")):
    shots = sorted((int(f[:-4]), f) for f in os.listdir(f"{root}/{name}-shots") if f.endswith(".jpg"))
    with open(f"{root}/{name}.txt", "w") as out:
        for e in R[name]["each"][1:3]:
            for t in e["letters"][-8:]:
                for k in range(7):
                    now = t - 17 + k * 1000 / 60; at = [s for s in shots if s[0] <= now] or shots[:1]
                    out.write(f"file '{root}/{name}-shots/{at[-1][1]}'\nduration {1/60:.6f}\n")
    label(text, f"{root}/{name}-label.png")
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-f", "concat", "-safe", "0", "-i", f"{root}/{name}.txt", "-vf", "scale=960:-2,fps=60", "-c:v", "libx264", "-crf", "12", "-pix_fmt", "yuv420p", f"{root}/{name}.mp4"], check=True)
subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", f"{root}/filmmain.mp4", "-i", f"{root}/filmfix.mp4", "-loop", "1", "-i", f"{root}/filmmain-label.png", "-loop", "1", "-i", f"{root}/filmfix-label.png", "-filter_complex",
  "[0:v]setpts=6*PTS[a];[1:v]setpts=6*PTS[b];[2:v][a]vstack=shortest=1[l];[3:v][b]vstack=shortest=1[r];[l][r]hstack=shortest=1,fps=30,format=yuv420p", "-c:v", "libx264", "-crf", "18", "-movflags", "+faststart", f"{root}/before-after.mp4"], check=True)
subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", f"{root}/before-after.mp4", "-vf", "trim=1:4,fps=4,scale=1100:-2,crop=1100:240:0:110,tile=1x12", "-frames:v", "1", f"{root}/sheet.png"], check=True)
print("video", os.path.getsize(f"{root}/before-after.mp4") // 1024, "KB")
