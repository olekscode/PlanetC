"
I start the games of Planet C online on the server, each as a systemd unit `planetc-game@<code>` of the user that runs the games.

## Responsibility:

- I ask systemd to start the unit of a game, and fail if it refuses.
- Before, I link a new game to my release (`<code>.release`, next to its settings file). The unit runs the game from that link, so a game started again after a crash or a restart keeps its release, even when a newer one is used. The unit removes the link once the game is closed.
- I use the systemd of that user (`systemctl --user`), so I need no administrator rights, and I can only start that user's own units, which are only Planet C games.

## Collaborators:

- `PCCoordinator` asks me to start a game once its settings file is written.
- The unit runs `PCGameCommandLineHandler` on the file `<code>.ston`. It is installed in piece 5 of the pilot.

## Public API and Key Messages

- `PCSystemdLauncher folder:release:` creates me, with the folder of the settings of the games and the folder of the release in use.
- `start:` with the code of a game.

```
(PCSystemdLauncher
	folder: '/srv/planetc-dev/games' asFileReference
	release: FileLocator imageDirectory asFileReference) start: 'K7M2'
```

### Implementation Points

- The code comes from `PCCoordinator>>newCode`, made only of letters and digits, so it is safe in the shell command. The folders are quoted.
"
Class {
	#name : 'PCSystemdLauncher',
	#superclass : 'Object',
	#instVars : [
		'folder',
		'release'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCSystemdLauncher class >> folder: aGamesFolder release: aReleaseFolder [
	"Create the launcher of the games whose settings are in aGamesFolder, which link new games to aReleaseFolder"

	^ self new setFolder: aGamesFolder release: aReleaseFolder
]

{ #category : 'launching' }
PCSystemdLauncher >> linkRelease: aCode [
	"Link <code>.release, next to the settings of the game, to my release, unless the game already has its link. The unit of the game runs from that link, and removes it when the game is closed"

	| link |
	link := folder / (aCode , '.release').
	(LibC runCommand:
		 'test -L ' , link fullName surroundedBySingleQuotes , ' || ln -s '
		 , release fullName surroundedBySingleQuotes , ' '
		 , link fullName surroundedBySingleQuotes) = 0 ifFalse: [
		self error: 'could not link the game ' , aCode , ' to its release' ]
]

{ #category : 'initialization' }
PCSystemdLauncher >> setFolder: aGamesFolder release: aReleaseFolder [

	folder := aGamesFolder.
	release := aReleaseFolder
]

{ #category : 'launching' }
PCSystemdLauncher >> start: aCode [
	"Start the unit of a game. A new game is first linked to my release, and keeps that link when it starts again, also after a new release is used"

	self linkRelease: aCode.
	(LibC runCommand: 'systemctl --user start planetc-game@' , aCode) = 0
		ifFalse: [ self error: 'systemd did not start the game ' , aCode ]
]
