"
I start the coordinator of Planet C online from the command line, as systemd runs it on the server: `pharo PlanetC.image planetc-coordinator`.

## Responsibility:

- I start a `PCCoordinator` with the settings of the server, read from the environment, and a `PCSystemdLauncher`.
- I create the tables that are missing and store the release I run, so that starting a new release needs nothing else.
- I give the same coordinator to `PCFullTestCommandLineHandler`, my subclass, which runs a full test with it.
- I keep the image running while the coordinator serves its pages.

## Collaborators:

- `PCCoordinator` serves the pages of the game masters and starts the games.
- `PCSystemdLauncher` starts each game as a systemd unit.
- `PCDatabase` stores the release when I start.

## Public API and Key Messages

- `planetc-coordinator` on the command line, with these environment variables, which systemd reads from a file that only the user of the games can read:
  - `PLANETC_DATABASE_URL` and `PLANETC_TOKEN_SECRET`, the same as for the games;
  - `PLANETC_GAMES_FOLDER`, where the settings file of each game and `games.map`, read by Apache, are written;
  - `PLANETC_COORDINATOR_PORT`, the local port that Apache passes the pages on to;
  - `PLANETC_BACKUPS_FOLDER` and `PLANETC_ADDRESS`, for the status page.
- The folder of the image is the release: its name is the name of the release, and its file `versions`, written by the build, gives the commits of `planetc`, `cormas`, `game_server` and the `libraries`, one `key=value` per line.

```
PLANETC_DATABASE_URL=psql://planetc:secret@localhost:5432/planetc \
PLANETC_TOKEN_SECRET=long-random-text \
PLANETC_GAMES_FOLDER=/var/lib/planetc/games PLANETC_COORDINATOR_PORT=8090 \
PLANETC_BACKUPS_FOLDER=/var/lib/planetc/backups PLANETC_ADDRESS=planetc.cormas.org \
pharo --headless PlanetC.image planetc-coordinator
```
"
Class {
	#name : 'PCCoordinatorCommandLineHandler',
	#superclass : 'CommandLineHandler',
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'accessing' }
PCCoordinatorCommandLineHandler class >> commandName [

	^ 'planetc-coordinator'
]

{ #category : 'accessing' }
PCCoordinatorCommandLineHandler class >> description [

	^ 'Serve the pages of the game masters of Planet C online and start their games'
]

{ #category : 'activation' }
PCCoordinatorCommandLineHandler >> activate [

	| environment |
	self activateHelp ifTrue: [ ^ self ].
	environment := Smalltalk os environment.
	self
		saveRelease: FileLocator imageDirectory asFileReference
		in: (environment at: 'PLANETC_DATABASE_URL').
	self coordinator startOn:
		(environment at: 'PLANETC_COORDINATOR_PORT') asInteger
]

{ #category : 'activation' }
PCCoordinatorCommandLineHandler >> coordinator [
	"The coordinator of the settings of the environment, which starts its games with systemd"

	| environment settings games release |
	environment := Smalltalk os environment.
	settings := Dictionary new.
	#( 'PLANETC_DATABASE_URL' 'PLANETC_TOKEN_SECRET'
	   'PLANETC_BACKUPS_FOLDER' 'PLANETC_ADDRESS' ) do: [ :key |
		settings at: key put: (environment at: key) ].
	release := FileLocator imageDirectory asFileReference.
	settings at: 'PLANETC_RELEASE' put: release basename.
	games := (environment at: 'PLANETC_GAMES_FOLDER') asFileReference.
	^ PCCoordinator
		  environment: settings
		  folder: games
		  launcher: (PCSystemdLauncher folder: games release: release)
]

{ #category : 'activation' }
PCCoordinatorCommandLineHandler >> saveRelease: aFolder in: aDatabaseUrl [
	"Create the tables that are missing and store the release of aFolder, named after it. Its versions file, written by the build, gives one key=value per line; the image adds its own version and that of its virtual machine"

	| versions database |
	versions := Dictionary new.
	(aFolder / 'versions') contents lines do: [ :line |
		versions at: (line copyUpTo: $=) put: (line copyAfter: $=) ].
	versions
		at: 'pharo' put: SystemVersion current imageVersionString;
		at: 'vm' put: Smalltalk vm interpreterSourceVersion.
	database := PCDatabase url: aDatabaseUrl.
	[
		database
			createSchema;
			saveRelease: aFolder basename versions: versions ] ensure: [
		database close ]
]
