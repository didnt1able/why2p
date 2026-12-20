#!/usr/bin/env python3
from pathlib import Path
from PIL import Image, ImageDraw

out = Path(__file__).resolve().parents[1] / "packaging" / "i2pd-desktop.png"
img = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
d.rounded_rectangle((16, 16, 240, 240), radius=48, fill=(18, 42, 38, 255))
d.ellipse((58, 58, 198, 198), outline=(61, 220, 151, 255), width=14)
d.ellipse((98, 98, 158, 158), fill=(61, 220, 151, 255))
d.polygon([(128, 46), (150, 86), (106, 86)], fill=(224, 177, 90, 255))
img.save(out)
print(out)
