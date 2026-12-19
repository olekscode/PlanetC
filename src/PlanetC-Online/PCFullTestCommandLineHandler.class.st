"
I run a full test of Planet C online from the command line, as `bin/deploy` of the deploy repo does after a new release starts.

## Responsibility:

- I build a coordinator from the settings of the environment, as `planetc-coordinator` does, without serving its pages.
- I run a `PCFullTest` as the first administrator, print its result and exit with success only when it passed.

## Collaborators:

- `PCCoordinatorCommandLineHandler`, my superclass, gives the coordinator and its settings.
- `PCDatabase` gives the first administrator.
- `PCFullTest` does the test.

## Public API and Key Messages

```
./pharo --headless PlanetC.image planetc-full-test
```

It needs the same settings as `planetc-coordinator`, and an administrator who can log in.

### Implementation Points

- The test game is started with systemd, like any game, so the coordinator that runs at the same time sees it in the games folder.
"
Class {
	#name : 'PCFullTestCommandLineHandler',
	#superclass : 'PCCoordinatorCommandLineHandler',
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'accessing' }
PCFullTestCommandLineHandler class >> commandName [

	^ 'planetc-full-test'
]

{ #category : 'accessing' }
PCFullTestCommandLineHandler class >> description [

	^ 'Play both sessions of a test game of Planet C online with pretend players, as the first administrator, then delete it'
]

{ #category : 'activation' }
PCFullTestCommandLineHandler >> activate [

	| coordinator check |
	self activateHelp ifTrue: [ ^ self ].
	coordinator := self coordinator.
	[
		check := (PCFullTest
			          of: coordinator
			          by: coordinator database firstAdministrator) run ]
		ensure: [ coordinator database close ].
	self stdout
		print: check;
		lf.
	check isOk
		ifTrue: [ self exitSuccess ]
		ifFalse: [ self exitFailure ]
]
