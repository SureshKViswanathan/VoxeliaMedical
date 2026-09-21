# Fractional reference-plane qualification probe

Run from the Medical repository root with the accepted Xcode toolchain:

```sh
swift run --package-path Tests/Probes/FractionalReferencePlane --scratch-path .build/fractional-reference-probe FractionalReferencePlaneProbe
```

This standalone synthetic probe imports the unchanged exact Core CPU renderer.
Medical's production package graph remains unchanged. It tests actual binary64
RGBA readback for both fractional meanings, two explicit maxima and empty,
partial and complete assessment: assessed zero is opaque zero, unknown is
transparent, nonendpoint values retain the expected mapped intensity. Pixel
budget refusal is tested on every case. Inputs are independently synthetic.

Add `--metal` to compare all cases against Core's public Metal executor with a
2e-6 channel tolerance and verify bounded allocation plus complete reservation
release after every readback. An unavailable Metal backend fails; it is not skipped.

This is not native-window, overlay, slab, clinical or performance
qualification. It does not replace owner verification or product integration.
