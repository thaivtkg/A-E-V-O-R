from PIL import Image, ImageDraw
from pathlib import Path

Path("apps/android/assets").mkdir(exist_ok=True)
base = Path("apps/android/android/app/src/main/res")
im = Image.new("RGBA", (1024, 1024))
draw = ImageDraw.Draw(im)
draw.rounded_rectangle((0, 0, 1023, 1023), 230, "#191D30")
draw.polygon(
    [
        (210, 730),
        (480, 285),
        (510, 260),
        (545, 285),
        (815, 730),
        (679, 730),
        (512, 467),
        (346, 730),
    ],
    "#A5B4FC",
)
draw.polygon(
    [(326, 794), (512, 554), (700, 794), (565, 794), (512, 725), (458, 794)], "#8B8DF8"
)
im.save("apps/desktop/aevor.ico")
im.resize((512, 512), Image.Resampling.LANCZOS).save("apps/android/assets/aevor.png")
for scale, size in zip(["m", "h", "xh", "xxh", "xxxh"], [48, 72, 96, 144, 192]):
    im.resize((size, size), Image.Resampling.LANCZOS).save(
        base / f"mipmap-{scale}dpi/ic_launcher.png"
    )
