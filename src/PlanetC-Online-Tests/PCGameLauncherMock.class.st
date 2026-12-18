"
I start the games of a `PCCoordinator` in this image, as `PCGameProcess` instances, instead of asking systemd. Tests use me, and so can someone who wants to try the coordinator on a computer without systemd.

```
| launcher |
launcher := PCGameLauncherMock
	folder: FileSystem memory root
	environment: { 'PLANETC_DATABASE_URL' -> 'psql://planetc:planetc@localhost:55432/planetc_test'. 'PLANETC_TOKEN_SECRET' -> 'secret' } asDictionary.
launcher stopAll
```
"
Class {
	#name : 'PCGameLauncherMock',
	#superclass : 'Object',
	#instVars : [
		'folder',
		'environment',
		'processes'
	],
	#category : 'PlanetC-Online-Tests',
	#package : 'PlanetC-Online-Tests'
}

{ #category : 'instance creation' }
PCGameLauncherMock class >> folder: aFolder environment: anEnvironment [

	^ self new setFolder: aFolder environment: anEnvironment
]

{ #category : 'initialization' }
PCGameLauncherMock >> setFolder: aFolder environment: anEnvironment [

	folder := aFolder.
	environment := anEnvironment.
	processes := OrderedCollection new
]

{ #category : 'launching' }
PCGameLauncherMock >> start: aCode [

	processes add: ((PCGameProcess
			  fromFile: folder / (aCode , '.ston')
			  environment: environment)
			 start;
			 yourself)
]

{ #category : 'launching' }
PCGameLauncherMock >> stopAll [

	processes do: [ :each | each stop ]
]
