# The video frame (sim_soc --video-ms) must be the RAM frame (--frame-ms) pixel by pixel.
import sys
from PIL import Image, ImageChops
a, b = Image.open(sys.argv[1]), Image.open(sys.argv[2])
box = ImageChops.difference(a, b).getbbox()
ones = sum(1 for p in a.getdata() if p)
print(("ok   video frame = RAM frame (%d white pixels)" % ones) if box is None and ones > 0 else "FAIL video differs in %s" % (box,))
print("PASS" if box is None and ones > 0 else "FAIL")
sys.exit(0 if box is None and ones > 0 else 1)
