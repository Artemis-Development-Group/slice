# Why Slice (and the reasons why I hate Soong)

Some of you coming across this repository may wonder why you would want to switch to Slice. Soong is trusted, backed by Google, and builds basically every Android ROM out there. None of that is why I started Slice. I started it because Soong is (in the nicest way possible) an unoptimized piece of junk. Google didn't take the time to optimize it properly, and I have proof here:

Slice cuts memory usage down to ~9GB (!) instead of constant OOMs on my 32GB 5950X machine

Efficiency problems, including but not limited to:

  An O(n^2) pattern that makes dependency edges grow quadratically
  Extra unneeded junk work
  Writing make text just so Kati can read it again instead of just building it itself
  Building Android.mk single-threaded no matter the -j count
  Slowness on a cold run, ~30 minutes on the same 5950X machine compared to Slice's ~2 minutes (!)

## More numbers for you (5950X, 32GB):
- Peak RAM: Soong ~19.5GB, Slice ~9GB
- Ninja output, same product: Soong 7.2GiB, Slice 3.3GiB
- Parity: 99.79% of Soong's target names on sdk_phone64_x86_64

### What Soong gets right
To be fair, Soong already dedupes order-only dependencies, shares global config variables, and writes big file contents to side files. It also handles the whole of AOSP, which is not easy.

### What Slice can't do (yet)
Slice is experimental. It is still missing some target names and generates some extra ones. 

ninja is fine though it did nothing wrong
