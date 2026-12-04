# Lowtide brand

The icon is a moon setting into still water. Its reflection is a sound wave: nine rounded bars that trace the mirrored half of the moon.

- `make-icon.py` draws all three app icon appearances (light, dark, tinted) straight into the asset catalog:

  ```sh
  python3 -m venv .venv && .venv/bin/pip install numpy scipy pillow
  .venv/bin/python Brand/make-icon.py App/Assets.xcassets/AppIcon.appiconset
  ```

- Shapes are signed distance fields rendered at 3x and filtered down. Colors mix in linear light with OKLab gradients, the bright parts get a soft bloom, and fine grain keeps the dark gradients from banding.
- The bar heights are the `WAVE` list in the script. Change those to change the wave.

Colors: night teal sky `#031A23` to `#16717A`, sea `#08333E` to `#010A0E`, moonlight `#FBFFFE` to `#BFEFEA`, and one warm accent `#FFC07A` where the moon meets the water.
