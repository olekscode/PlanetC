"
I start the coordinator of Planet C online from the command line, as systemd runs it on the server: `pharo PlanetC.image planetc-coordinator`.

## Responsibility:

- I start a `PCCoordinator` with the settings of the server, read from the environment, and a `PCSystemdLauncher`.
- I keep the image running while the coordinator serves its pages.

## Collaborators:

- `PCCoordinator` serves the pages of the game masters and starts the games.
- `PCSystemdLauncher` starts each game as a systemd unit.

## Public API and Key Messages

- `planetc-coordinator` on the command line, with these environment variables, which systemd reads from a file that only the user of the games can read:
  - `PLANETC_DATABASE_URL` and `PLANETC_TOKEN_SECRET`, the same as for the games;
  - `PLANETC_RELEASE`, the name of this release in the `releases` table;
  - `PLANETC_GAMES_FOLDER`, where the settings file of each game and `games.map`, read by Apache, are written;
  - `PLANETC_COORDINATOR_PORT`, the local port that Apache passes the pages on to.

```
PLANETC_DATABASE_URL=psql://planetc:secret@localhost:5432/planetc \
PLANETC_TOKEN_SECRET=long-random-text PLANETC_RELEASE=2026-12-18 \
PLANETC_GAMES_FOLDER=/var/lib/planetc/games PLANETC_COORDINATOR_PORT=8090 \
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
	(PCCoordinator
		 environment: environment
		 folder: (environment at: 'PLANETC_GAMES_FOLDER') asFileReference
		 launcher: PCSystemdLauncher new) startOn:
		(environment at: 'PLANETC_COORDINATOR_PORT') asInteger
]
