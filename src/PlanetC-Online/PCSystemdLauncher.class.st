"
I start the games of Planet C online on the server, each as a systemd unit `planetc-game@<code>` of the user that runs the games.

## Responsibility:

- I ask systemd to start the unit of a game, and fail if it refuses.
- I use the systemd of that user (`systemctl --user`), so I need no administrator rights, and I can only start that user's own units, which are only Planet C games.

## Collaborators:

- `PCCoordinator` asks me to start a game once its settings file is written.
- The unit runs `PCGameCommandLineHandler` on the file `<code>.ston`. It is installed in piece 5 of the pilot.

## Public API and Key Messages

- `start:` with the code of a game.

```
PCSystemdLauncher new start: 'K7M2'
```

### Implementation Points

- The code comes from `PCCoordinator>>newCode`, made only of letters and digits, so it is safe in the shell command.
"
Class {
	#name : 'PCSystemdLauncher',
	#superclass : 'Object',
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'launching' }
PCSystemdLauncher >> start: aCode [

	(LibC runCommand: 'systemctl --user start planetc-game@' , aCode) = 0
		ifFalse: [ self error: 'systemd did not start the game ' , aCode ]
]
