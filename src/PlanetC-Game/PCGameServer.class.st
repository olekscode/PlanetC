Class {
	#name : 'PCGameServer',
	#superclass : 'CMGameServer',
	#instVars : [
		'agents',
		'game',
		'shown'
	],
	#classVars : [
		'PagesFolder'
	],
	#category : 'PlanetC-Game',
	#package : 'PlanetC-Game'
}

{ #category : 'as yet unclassified' }
PCGameServer class >> image: aFileName [
	^ ((IceRepository registry detect: [ :r | r name = 'PlanetC' ]) location / 'images' / aFileName)
		binaryReadStreamDo: [ :stream | stream upToEnd ]
]

{ #category : 'pages' }
PCGameServer class >> map: aPath to: aFile cacheControl: aString on: aDispatcher [

	aDispatcher map: aPath to: [ :request :response |
			response entity: (ZnEntity
					 with: (aFile binaryReadStreamDo: [ :stream | stream upToEnd ])
					 type: (ZnMimeType forFilenameExtension: aFile extension)).
			response headers at: 'Cache-Control' put: aString.
			response ]
]

{ #category : 'pages' }
PCGameServer class >> mapPagesAt: somePaths on: aDispatcher [
	"Serve every file of the pages folder at its own path, and the page at each of somePaths. All the paths share one page, which shows the screens of its address"

	| folder |
	folder := self pagesFolder asFileReference.
	folder allFiles do: [ :file |
			self
				map: '/' , (file relativeTo: folder) pathString
				to: file
				cacheControl: 'max-age=86400'
				on: aDispatcher ].
	somePaths do: [ :path |
			self
				map: path
				to: folder / 'index.html'
				cacheControl: 'no-store'
				on: aDispatcher ]
]

{ #category : 'accessing' }
PCGameServer class >> pagesFolder [

	^ PagesFolder
]

{ #category : 'accessing' }
PCGameServer class >> pagesFolder: aFileReference [
	"Serve the built pages of this folder, the dist folder of planetc-frontend-simple, in the games that start from now on. With nil, serve the pages of the web folder of PlanetC"

	PagesFolder := aFileReference
]

{ #category : 'as yet unclassified' }
PCGameServer class >> web: aFileName [
	^ ((IceRepository registry detect: [ :r | r name = 'PlanetC' ]) location / 'web' / aFileName) contents
]

{ #category : 'projection' }
PCGameServer >> acceptProjection: aClient [
	(self isProjection: aClient) ifFalse: [ ^ self ].
	self sendShownTo: aClient.
	aClient sendMessage: (Dictionary new
		at: 'type' put: 'gmAccepted';
		at: 'addresses' put: self localNetworkAddresses;
		at: 'port' put: self portNumber;
		yourself)
]

{ #category : 'as yet unclassified' }
PCGameServer >> agentFor: aClient [
	^ agents at: aClient name
]

{ #category : 'initialization' }
PCGameServer >> assignAgents [
	agents := Dictionary new.
	self assignableRoles do: [ :role |
		| entities |
		entities := role entitiesIn: game cormasModel.
		(self playersOf: role) withIndexDo: [ :client :index |
			agents at: client name put: (entities at: index) ] ]
]

{ #category : 'as yet unclassified' }
PCGameServer >> assignRanger: aPlayer [
	self players
		do: [ :c | c role: PCHouseHoldRole ].
	aPlayer role: PCRangerRole
]

{ #category : 'as yet unclassified' }
PCGameServer >> assignRole: aRoleName toPlayerNamed: aPlayerName [
	| player role |
	game phase = 'lobby' ifFalse: [ ^ 'notInLobby' ].
	player := self players
		detect: [ :c | c name = aPlayerName ]
		ifNone: [ ^ 'unknownPlayer' ].
	aRoleName isEmpty
		ifTrue: [ player role: CMGameNoRole ]
		ifFalse: [
			role := self assignableRoles
				detect: [ :r | r roleName = aRoleName ]
				ifNone: [ ^ 'unknownRole' ].
			role = PCRangerRole
				ifTrue: [ self assignRanger: player ]
				ifFalse: [
					(player role ~= role and: [ (self playersOf: role) size >= (self capacityOf: role) ])
						ifTrue: [ ^ 'roleFull' ].
					player role: role ] ].
	whenClientConnectedBlock value: player.
	^ 'ok'
]

{ #category : 'as yet unclassified' }
PCGameServer >> assignableRoles [
	^ game availableRoles reject: [ :role | role = PCGameMasterRole ]
]

{ #category : 'testing' }
PCGameServer >> canStart [
	^ (self players allSatisfy: #hasRole)
		and: [ (self playersOf: PCHouseHoldRole) notEmpty
		and: [ (self playersOf: PCRangerRole) notEmpty
		and: [ self assignableRoles allSatisfy: [ :r | (self playersOf: r) size <= (self capacityOf: r) ] ] ] ]
]

{ #category : 'as yet unclassified' }
PCGameServer >> capacityOf: aRole [
	^ aRole = PCRangerRole
		ifTrue: [ 1 ]
		ifFalse: [20]
]

{ #category : 'testing' }
PCGameServer >> client: newClient canReplace: oldClient [
	"Once the game has started, a player can continue on any device."

	^ (super client: newClient canReplace: oldClient)
		or: [ game isInLobby not and: [ self players includes: oldClient ] ]
]

{ #category : 'closing' }
PCGameServer >> closeGame [
	"End the game for good and open a new one, which the same page of the game master controls. The players leave, and join the new game if they want"

	game phase = 'ended' ifFalse: [ ^ 'notReady' ].
	self tellGameClosedTo: self players.
	mutex critical: [
			self players do: [ :each |
					clients removeKey: each name.
					[ each disconnect ] onErrorDo: [ :e | self log: e ] ] ].
	game newGame.
	^ 'ok'
]

{ #category : 'accessing' }
PCGameServer >> enlargeSendBuffer [
	"Let a whole file fit in the buffer of a connection. When the buffer is full, Pharo tries to send again without a pause, so one slow phone would block the rest of the image"

	server serverSocket setOption: 'SO_SNDBUF' value: 2 ** 20
]

{ #category : 'accessing' }
PCGameServer >> game [

	^ game
]

{ #category : 'accessing' }
PCGameServer >> game: anObject [

	game := anObject
]

{ #category : 'as yet unclassified' }
PCGameServer >> gameMasterPage [
	^ self class web: 'gm.html'
]

{ #category : 'as yet unclassified' }
PCGameServer >> handleData: aDictionary forClient: aClient [
	| type |
	[ type := aDictionary at: 'type' ifAbsent: [ ^ self ].
	type = 'ping' ifTrue: [ ^ aClient sendPongMessage ].
	type = 'projectionLogin' ifTrue: [ ^ self acceptProjection: aClient ].
	(type beginsWith: 'gm') ifTrue: [ ^ self handleGameMasterRequest: aDictionary from: aClient ].
	type = 'move' ifTrue: [ ^ game submit: (aDictionary at: 'harvesterCells') from: aClient ].
	type = 'protect' ifTrue: [ ^ game submit: (aDictionary at: 'cells') from: aClient ] ]
		on: Error
		do: [ :e | self log: 'Bad message from ', aClient name, ': ', e messageText ]

]

{ #category : 'as yet unclassified' }
PCGameServer >> handleGameMasterRequest: aDictionary from: aClient [
	| type players reply answer canStart seconds |
	type := aDictionary at: 'type'.

	type = 'gmLogin' ifTrue: [
		aClient name = '[GM]' ifFalse: [ ^ self acceptProjection: aClient ].
		aClient role: PCGameMasterRole.
		game catchUp: aClient.
		^ aClient sendMessage: (Dictionary new
			at: 'type' put: 'gmAccepted';
			at: 'addresses' put: self localNetworkAddresses;
			at: 'port' put: self portNumber;
			yourself) ].

		(self isProjection: aClient)
		ifFalse: [ (aClient role = PCGameMasterRole and: [ aClient name = '[GM]' ]) ifFalse: [ ^ self ] ].
	players := self players.
	canStart := self canStart.
	reply := Dictionary new at: 'type' put: type; yourself.
	answer := [ :result | aClient sendMessage: (reply at: 'result' put: result; yourself) ].

	type = 'gmPlayers' ifTrue: [
		reply
			at: 'phase' put: game phase;
			at: 'session' put: game session;
			at: 'canStart' put: canStart;
			at: 'roles' put: (self assignableRoles collect: [ :r |
				Dictionary new
					at: 'name' put: r roleName;
					at: 'assigned' put: (self playersOf: r) size;
					at: 'capacity' put: (self capacityOf: r);
					yourself ]);
			at: 'players' put: ((players sorted: [ :a :b | a name asLowercase <= b name asLowercase ])
				collect: [ :c |
					Dictionary new
						at: 'name' put: c name;
						at: 'connected' put: c isConnected;
						at: 'role' put: (c hasRole ifTrue: [ c role roleName ] ifFalse: [ '' ]);
						yourself ]).
		game phase = 'lobby' ifFalse: [
			reply
				at: 'round' put: game cormasModel currentStep;
				at: 'maxRounds' put: game cormasModel maxSteps;
				at: 'secondsLeft' put: game secondsLeft ].
		^ aClient sendMessage: reply ].

	type = 'gmGrid' ifTrue: [
		game phase = 'lobby' ifFalse: [ game broadcastState ].
		game phase = 'householdsDone' ifTrue: [ game broadcastMoves ].
		^ self ].

	type = 'gmStart' ifTrue: [
		game phase = 'lobby' ifFalse: [ ^ answer value: 'alreadyStarted' ].
		canStart ifFalse: [ ^ answer value: 'missingRoles' ].
		game startGame.
		^ answer value: 'started' ].

	type = 'gmProceed' ifTrue: [
		seconds := (((aDictionary at: 'seconds' ifAbsent: [ 60 ]) asInteger) max: 5) min: 3600.
		^ answer value: ([ game proceed: seconds ]
			on: Error
			do: [ :e |
				self log: 'Step failed: ' , e description.
				'Error: ' , e description ]) ].

	type = 'gmAssignRole' ifTrue: [
		^ answer value: (self
			assignRole: (aDictionary at: 'role' ifAbsent: [ '' ])
			toPlayerNamed: (aDictionary at: 'player' ifAbsent: [ '' ])) ].
	type = 'gmNextSession' ifTrue: [
		^ answer value: ([ game startSecondSession ] on: Error do: [ :e | e messageText ]) ].
	type = 'gmFinish' ifTrue: [ ^ answer value: game finish ].
	(type = 'gmClose' and: [ aClient role = PCGameMasterRole ]) ifTrue: [ ^ answer value: self closeGame ].

	type = 'gmShowCharts' ifTrue: [
		^ self broadcast: (game resultsMessage at: 'type' put: 'charts'; yourself) ].

	type = 'gmShow' ifTrue: [
		shown := aDictionary at: 'shown'.
		^ self clients
			select: [ :each | (self isProjection: each) and: [ each isConnected ] ]
			thenDo: [ :each | self sendShownTo: each ] ].
	type = 'gmShowQr' ifTrue: [ ^ self broadcast: (Dictionary new at: 'type' put: 'showQr'; at: 'show' put: (aDictionary at: 'show'); yourself) ].
	type = 'gmShowTab' ifTrue: [ ^ self broadcast: (Dictionary new at: 'type' put: 'showTab'; at: 'tab' put: (aDictionary at: 'tab'); yourself) ].
	type = 'gmShowBirds' ifTrue: [ ^ self broadcast: (Dictionary new at: 'type' put: 'showBirds'; at: 'show' put: (aDictionary at: 'show'); yourself) ].

	type = 'gmMove' ifTrue: [
		^ answer value: (game
			changeMove: (aDictionary at: 'harvesterCells')
			ofHousehold: (aDictionary at: 'household')) ]
]

{ #category : 'as yet unclassified' }
PCGameServer >> householdClients [
	^ self playersOf: PCHouseHoldRole
]

{ #category : 'initialization' }
PCGameServer >> initialize [
	super initialize.
	agents := Dictionary new.
	shown := Dictionary new
]

{ #category : 'projection' }
PCGameServer >> isProjection: aClient [
	^ self projection isProjection: aClient
]

{ #category : 'pages' }
PCGameServer >> mapOldPagesOn: dispatcher [
	self mapSharedFilesOn: dispatcher.
	dispatcher map: '/' to: [ :request :response |
		response entity: (ZnEntity html: (self class web: 'index.html')).
		response headers at: 'Cache-Control' put: 'no-store'.
		response ].
	dispatcher map: '/style.css' to: [ :request :response |
		response entity: (ZnEntity with: (self class web: 'style.css') type: (ZnMimeType fromString: 'text/css')).
		response headers at: 'Cache-Control' put: 'no-store'.
		response ].
	dispatcher map: '/app.js' to: [ :request :response |
		response entity: (ZnEntity with: (self class web: 'app.js') type: (ZnMimeType fromString: 'application/javascript')).
		response headers at: 'Cache-Control' put: 'no-store'.
		response ].
	dispatcher map: '/gm' to: [ :request :response |
		response entity: (ZnEntity html: (self class web: 'gm.html')).
		response headers at: 'Cache-Control' put: 'no-store'.
		response ].
	dispatcher map: '/gm.css' to: [ :request :response |
		response entity: (ZnEntity with: (self class web: 'gm.css') type: (ZnMimeType fromString: 'text/css')).
		response headers at: 'Cache-Control' put: 'no-store'.
		response ].
	dispatcher map: '/gm.js' to: [ :request :response |
		response entity: (ZnEntity with: (self class web: 'gm.js') type: (ZnMimeType fromString: 'application/javascript')).
		response headers at: 'Cache-Control' put: 'no-store'.
		response ].
	dispatcher map: '/charts.js' to: [ :request :response |
		response entity: (ZnEntity with: (self class web: 'charts.js') type: (ZnMimeType fromString: 'application/javascript')).
		response headers at: 'Cache-Control' put: 'no-store'.
		response ].
	dispatcher map: '/icons/bird.png' to: [ :request :response |
		response entity: (ZnEntity with: (self class image: 'bird.png') type: (ZnMimeType fromString: 'image/png')) ].
	dispatcher map: '/icons/poussin.png' to: [ :request :response |
		response entity: (ZnEntity with: (self class image: 'poussin.png') type: (ZnMimeType fromString: 'image/png')) ].
]

{ #category : 'as yet unclassified' }
PCGameServer >> nameFor: anAgent [
	^ agents keyAtValue: anAgent ifAbsent: [ '' ]
]

{ #category : 'as yet unclassified' }
PCGameServer >> playersOf: aRole [
	^ self clients select: [ :c | c role = aRole ]
]

{ #category : 'as yet unclassified' }
PCGameServer >> refuses: aClient [
	^ aClient name = '[GM]'
		and: [ (aClient handshake at: 'gameMaster' ifAbsent: [ false ]) ~= true ]
]

{ #category : 'projection' }
PCGameServer >> sendShownTo: aClient [
	"Tell the projection what the game master's page shows: the QR code or the players, the address to join, the animals"

	aClient sendMessage: {
			('type' -> 'gmShow').
			('shown' -> shown) } asDictionary
]

{ #category : 'accessing' }
PCGameServer >> serveOn: aPortNumber [
	"Serve the game as it is, such as a game read back from a file"

	| wsDelegate dispatcher |
	server ifNotNil: [ self error: 'Already running!' ].
	self stopOtherServersOn: aPortNumber.
	dispatcher := ZnDispatcherDelegate new.
	wsDelegate := ZnWebSocketDelegate
		              map: '/'
		              to: [ :ws | self handleWebSocket: ws ].

	dispatcher
		map: '/ws'
		to: [ :request :response | wsDelegate handleRequest: request ].
	self class pagesFolder
		ifNil: [ self mapOldPagesOn: dispatcher ]
		ifNotNil: [
		self class mapPagesAt: #( '/' '/gm' '/projection' ) on: dispatcher ].

	"A phone opens several connections while it loads its page, and Zinc refuses them above 32. Each connection takes 3 places in the table of the virtual machine, which starts with 256: a connection beyond them fails"
	Smalltalk vm maxExternalSemaphoresSilently: 1024.
	server := self startZincFrom: aPortNumber.
	server maximumNumberOfConcurrentConnections: 200.
	self enlargeSendBuffer.
	self log: 'Started a server at localhost:' , server port printString.
	server delegate: dispatcher
]

{ #category : 'accessing' }
PCGameServer >> startOn: aPortNumber [
	"Start a new game and serve it"

	self isRunning ifTrue: [ self error: 'Already running!' ].
	game newGame.
	self serveOn: aPortNumber
]

{ #category : 'closing' }
PCGameServer >> tellGameClosedTo: someClients [
	"Tell the pages that the game is over for good. Without this message, a page that loses its connection tries to come back"

	someClients
		select: #isConnected
		thenDo: [ :each |
		each sendMessage: { ('type' -> 'gameClosed') } asDictionary ]
]
