"
I test that a `PCGameServer` serves the built pages of the folder named by `PCGameServer class>>pagesFolder:`.
"
Class {
	#name : 'PCPagesTest',
	#superclass : 'PCGameTestCase',
	#instVars : [
		'previousFolder'
	],
	#category : 'PlanetC-Model-Tests',
	#package : 'PlanetC-Model-Tests'
}

{ #category : 'helpers' }
PCPagesTest >> get: aPath [

	^ ZnClient new
		  url: 'http://localhost:' , server portNumber printString , aPath;
		  get;
		  response
]

{ #category : 'running' }
PCPagesTest >> setUp [

	| folder |
	super setUp.
	previousFolder := PCGameServer pagesFolder.
	folder := FileSystem memory root / 'dist'.
	(folder / 'assets') ensureCreateDirectory.
	folder / 'index.html' writeStreamDo: [ :stream |
		stream << 'the page' ].
	folder / 'assets' / 'app.js' writeStreamDo: [ :stream |
		stream << 'the script' ].
	PCGameServer pagesFolder: folder.
	server serveOn: 18200
]

{ #category : 'running' }
PCPagesTest >> tearDown [

	server stop.
	PCGameServer pagesFolder: previousFolder.
	super tearDown
]

{ #category : 'tests' }
PCPagesTest >> testServesThePagesOfTheFolder [

	#( '/' '/gm' '/projection' ) do: [ :each |
		self assert: (self get: each) contents equals: 'the page' ].
	self
		assert: (self get: '/assets/app.js') contents
		equals: 'the script'.
	self
		assert: (self get: '/assets/app.js') contentType
		equals: ZnMimeType applicationJavascript.
	self assert: (self get: '/assets/missing.js') code equals: 404
]
