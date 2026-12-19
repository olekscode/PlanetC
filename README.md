# PlanetC

Planet C for **Cormas dev** and the generic Cormas game server `v0.3.0`. For Cormas master, use the release tag `2026-12-04`.

## Install

1. In a new Pharo 13 image, load Cormas and the game server:

```smalltalk
Metacello new
	baseline: 'Cormas';
	repository: 'github://cormas/cormas:8c2602780b232cea1f761953b538d03be991c2fc';
	load.
```
Then:

```smalltalk
Metacello new
	baseline: 'CormasGameServer';
	repository: 'github://cormas/cormas-game-server:v0.3.0';
	onConflict: [ :e | e useIncoming ];
	onUpgrade: [ :e | e useIncoming ];
	load.
```

2. Clone Planet C into the `Models` folder of your Cormas workspace:


```bash
cd ~/Cormas/Models
git clone https://github.com/sou-design/PlanetC.git
```

3. Clone the pages, from the private repository `planetc-frontend`, and tell Planet C where their built files are (here, in a clone in `~/dev`). Without them, a game does not start:

```smalltalk
PCGameServer pagesFolder: FileLocator home / 'dev' / 'planetc-frontend' / 'dist'
```

## Old version (Cormas master)

The version of `2026-12-04` works with Cormas master:

```smalltalk
Metacello new
	baseline: 'PlanetC';
	repository: 'github://sou-design/PlanetC:2026-12-04';
	load.
```
