# Eval

[Français](README.md)

A physics calculator for iPhone and iPad, written in SwiftUI: sheets of literal formulas, variables and units, with live results, dimensional analysis, unit conversion, simplification, equation solving (exact for polynomials up to degree 2, numerical beyond) and a scanner for formulas on paper. It works offline (iOS 17 or later; the scanner needs iOS 18).

This page covers the essentials. The [French README](README.md) goes into more detail.

## Get started

Open `Eval.xcodeproj` in Xcode, choose the **Eval** scheme and run it on an iPhone or iPad simulator. To run on a device, choose your signing team in **Signing & Capabilities**. The `EvalCore` engine is a local Swift package without external dependencies.

## Use

Write one formula, variable or comparison per line, in any order. A line that ends with `=` shows its value, as in Notes.

```text
# Kinetic energy
E = 0.5 * m * v²
m = 80 kg
v = 5 m/s
E =
```

The last line shows **E = 1000 J**.

- **Sheets** are listed in the **Calculate** tab, sorted by date or title, with folders, a search field and 23 examples. A deleted sheet comes back with **Undo**, or for 30 days from **Recently Deleted**. **Export All Sheets** makes a file that **Import Sheets…** reads back. With iCloud on for Eval, sheets are the same on all the devices of a person, in their private storage.
- **Readings that may surprise** are explained under the line, with a button that rewrites it. Next to `m = 80 kg`, `0.5 m v²` reads as 0.5 metre: Eval offers `0.5 * m * v²`. The same goes for an angle read in radians, a constant that the sheet does not declare, or `200 + 10 %`. A product without signs is one name: for `mgh`, Eval offers `m * g * h`.
- **Ruler:** touch and hold a tinted value, then drag to change it. Every result follows.
- **Plot:** touch and hold a line, then choose **Plot Against**. Pinch to zoom, and add up to three other curves of the same dimension.
- **Simplify** appears above the menu of a formula that has a shorter form.
- **Math notation:** a setting edits lines as they are displayed, with real fractions, exponents and roots.
- **Scan Formula** reads what is inside the frame, on the device. Without Apple Intelligence, you check the lines against the photo before they are added.
- **Reference** lists constants and units, with their values, kinds and sources.

## Syntax

| Write | Meaning |
| --- | --- |
| `+ - * / ^`, `×`, `÷`, `²`, `√`, `2a`, `3(a + 1)` | operators and implicit products |
| `5 m`, `2 kg*m/s²` | a space before the unit, none inside it |
| `1.5e-3`, `5.2*10^3`, `2 500`, `½` | numbers; the decimal separator is a point or a comma |
| `1 h 30 min`, `5 m 20 cm`, `20 °C`, `68 °F` | durations, lengths, temperatures |
| `v → km/h`, or `v -> km/h` | shows the value in another unit |
| `# title`, `// note` | notes |
| `==` | checks the dimensions and the values of both sides |
| `sin 30°`, `ln 2`, `cos²(x)`, `\|x\|` | functions; angles are in radians without `°` or `deg` |
| `max(2.5; 3)`, `root(27; 3)`, `log(8; 2)` | several arguments, separated by a semicolon |
| `f(x) = x² + 1`, then `f(3) =` | your own functions |
| `35 %`, `n!` | percentage (0.35) and factorial |

Names are case-sensitive: `g` is standard gravity and `G` the gravitational constant. A declaration replaces a constant in the whole sheet. If `e` is not declared, it is the elementary charge: write `exp(x)` for the exponential.

### Solve an equation

Write the equation, then the name to find followed by `=`:

```text
3x^2 + 2x - 3 = 0
x =
```

The second line shows **(−1 ± √10)/3 ≈ 0.720759; −1.38743**. Units are respected: with `m = 80 kg` and `1000 J = 0.5 * m * v^2`, `v =` shows both speeds. `v = ? m/s` declares an unknown with its unit, found from the only `==` relation that contains it.

### Limits

Eval does not solve systems of several equations, nor propagate uncertainties. Values are `Double`, shown with 6 significant digits (3 to 12 in **Settings**).

## Structure and checks

- `EvalApp/`: the SwiftUI interface. `EvalExtension/` adds the Control Center button that opens Eval.
- `Sources/EvalCore/`: the engine, independent of SwiftUI. Its tests are in `Tests/EvalCoreTests/`.
- `Android/`: the Android app (Kotlin and Compose), on the same engine. It is not released yet.

```sh
swift test
xcodebuild -project Eval.xcodeproj -scheme Eval \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/eval-derived CODE_SIGNING_ALLOWED=NO build
```

Constants come from [NIST CODATA 2022](https://physics.nist.gov/cuu/pdf/all.pdf), the [BIPM SI Brochure](https://www.bipm.org/en/publications/si-brochure), the International Astronomical Union and the NIST DLMF. Each entry keeps its source.

## Release

Two workflows in the Actions tab of GitHub: **TestFlight** sends a build to the testers, and **Release**, from `main`, also prepares the App Store version and a GitHub release. The version follows the latest `v*` tag. The steps are shared by all the apps, in [Atom-Shared](https://github.com/atomtoto/Atom-Shared#releases). The Android app is not part of it.
