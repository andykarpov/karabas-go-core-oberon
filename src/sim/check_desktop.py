# The desktop check: the System.Log area of after.pgm = the reference (the typed command and its
# "copying" answer), and the model wrote blocks of the image.
import re, sys
from PIL import Image, ImageChops
frame, ref, log = sys.argv[1:4]
a = Image.open(frame).crop((640, 0, 1024, 60)).convert('L')
b = Image.open(ref).convert('L')
box = ImageChops.difference(a, b).getbbox()
m = re.search(r'written (\d+)', open(log).read())
wr = int(m.group(1)) if m else 0
print(("ok  " if box is None else "FAIL") + " System.Log = reference" + ("" if box is None else " (differs in %s)" % (box,)))
print(("ok  " if wr > 0 else "FAIL") + " blocks written: %d" % wr)
ok = box is None and wr > 0
print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
