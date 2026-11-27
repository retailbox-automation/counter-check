"""Renders a synthetic dealer sheet that prints no price on each line — only a menu total, charges and a total — in the
layout dealers use (header box with customer and VIN, bulleted services). Every name and number is made up (the VIN is
the well-known example VIN 1HGCM82633A004352). Used to check the "no per-line prices" path of the app in the simulator.
    python3 make_unpriced_sample.py <out.jpg>      (needs Pillow)"""
import sys
from io import BytesIO
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 1275, 1650
ARIAL = "/System/Library/Fonts/Supplemental/Arial.ttf"
BOLD = "/System/Library/Fonts/Supplemental/Arial Bold.ttf"
f = lambda size, bold=False: ImageFont.truetype(BOLD if bold else ARIAL, size)

img = Image.new("RGB", (W, H), (246, 246, 243))
d = ImageDraw.Draw(img)
# header box
d.rounded_rectangle([250, 120, 990, 300], radius=12, outline=(90, 90, 90), width=2)
rows = [("VIN:", "1HGCM82633A004352", "RO #:", "123456"), ("Customer:", "SAMPLE, JORDAN", "Date:", "11/20/2026"),
        ("Model:", "RX 350", "Year:", "2024"), ("Advisor:", "000000 - Alex Example", "Odometer:", "20,000")]
for i, (a, b, c, e) in enumerate(rows):
    y = 140 + i * 38
    d.text((380, y), a, font=f(22, True), fill=(30, 30, 30), anchor="ra")
    d.text((392, y), b, font=f(22), fill=(30, 30, 30))
    d.text((820, y), c, font=f(22, True), fill=(30, 30, 30), anchor="ra")
    d.text((832, y), e, font=f(22), fill=(30, 30, 30))
d.text((250, 330), "Recommended Maintenance (20K)", font=f(26), fill=(20, 20, 20))
d.text((250, 366), "20,000 MILE INTERVAL SCHEDULED MAINTENANCE", font=f(28), fill=(20, 20, 20))
d.text((250, 402), "PREFERRED SERVICE", font=f(28), fill=(20, 20, 20))
services = ["REPLACE Engine Oil and Oil Filter", "INSTALL Premium Engine Oil Conditioner", "PERFORM Tire Rotation",
            "REPLACE Cabin Filter, Incl. Fresh Sanitizer (Kills Odors)", "PERFORM Multi-Point Inspection",
            "PERFORM Wheel Alignment", "PERFORM Fuel Injection Cleaning Service", "PERFORM A/C Evaporator Cleaning Service"]
for i, s in enumerate(services):
    y = 460 + i * 34
    d.text((270, y), "•  " + s, font=f(23), fill=(25, 25, 25))
totals = [("Menu Total:", "$ 672.00"), ("Shop Charges:", "$ 78.29"), ("Tax:", "$ 48.77"), ("Fees:", "$ 1.99")]
for i, (a, b) in enumerate(totals):
    y = 1010 + i * 32
    d.text((1000, y), a, font=f(23), fill=(25, 25, 25), anchor="ra")
    d.text((1160, y), b, font=f(23), fill=(25, 25, 25), anchor="ra")
d.line([240, 1150, 1170, 1150], fill=(120, 120, 120), width=2)
d.text((1000, 1168), "TOTAL:", font=f(25, True), fill=(20, 20, 20), anchor="ra")
d.text((1160, 1168), "$ 801.05", font=f(25, True), fill=(20, 20, 20), anchor="ra")
d.text((120, 1330), "Services suggested in this schedule are this dealer's recommendations.", font=f(18), fill=(60, 60, 60))
d.line([820, 1400, 1150, 1400], fill=(60, 60, 60), width=2)
d.text((880, 1410), "Customer Signature", font=f(22), fill=(60, 60, 60))
# phone-photo look: slight rotation, blur, JPEG
img = img.rotate(0.7, resample=Image.Resampling.BICUBIC, expand=False, fillcolor=(232, 232, 228)).filter(ImageFilter.GaussianBlur(0.6))
buf = BytesIO(); img.save(buf, "JPEG", quality=70); buf.seek(0)
Image.open(buf).convert("RGB").save(sys.argv[1], "JPEG", quality=85)
