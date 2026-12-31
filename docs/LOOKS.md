# Colour looks to share

A `.starlook` file holds one colour look of Starumi. It works on iPhone and on Windows.

## Share one

1. Open **Colour** in the player and make a look, then save it under a name.
2. Choose **Share look** on an iPhone, or **Save as a file** on Windows.

## Add one

- In the player, open **Colour** and choose **Import a look**.
- On Windows, a double click on the file does the same. On an iPhone, open it from Files, or share it with Starumi.

The look appears among your own. When you have one with the same name already, you keep both.

## What is inside

It is text in JSON, so you can read and write one yourself:

```json
{
  "starlook": 1,
  "name": "Midnight",
  "strength": 80,
  "controls": { "exposure": 5, "glow": 20 },
  "bands": { "blue": [12, -4, -4] },
  "curves": { "all": [0, 22, 50, 78, 100] }
}
```

Only `starlook` has to be there, along with something that changes the picture. What is left out stays at rest. Numbers that go too far stop at the end, and names that Starumi doesn't know are ignored.

| Part | What it takes |
| --- | --- |
| `name` | Up to 40 letters |
| `strength` | 1 to 100 |
| `controls`, −100 to 100 | `exposure`, `contrast`, `highlights`, `shadows`, `whites`, `blacks`, `warmth`, `tint`, `saturation`, `vibrance`, `skin` |
| `controls`, 0 to 100 | `fade`, `split`, `sharpness`, `glow`, `grain`, `vignette` |
| `bands` | `red`, `orange`, `yellow`, `green`, `aqua`, `blue`, `purple`, `pink`. Each has hue, saturation and brightness, −100 to 100 |
| `curves` | `all`, `red`, `green`, `blue`. Each has five heights from dark to bright, 0 to 100. A straight one is `[0, 25, 50, 75, 100]` |

A file is 64 KB at most, and holds no pictures and no code.
