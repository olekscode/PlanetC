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
PCPagesTest class >> newPagesFolder [
	"Answer a small folder of built pages in memory, for the tests that serve a game without the real ones"

	| folder |
	folder := FileSystem memory root / 'dist'.
	(folder / 'assets') ensureCreateDirectory.
	folder / 'index.html' writeStreamDo: [ :stream |
		stream << 'the page' ].
	folder / 'home.html' writeStreamDo: [ :stream |
		stream << 'the home page' ].
	folder / 'dashboard.html' writeStreamDo: [ :stream |
		stream << 'the dashboard' ].
	folder / 'assets' / 'app.js' writeStreamDo: [ :stream |
		stream << 'the script' ].
	^ folder
]

{ #category : 'helpers' }
PCPagesTest >> get: aPath [

	^ ZnClient new
		  url: 'http://localhost:' , server portNumber printString , aPath;
		  get;
		  response
]

{ #category : 'running' }
PCPagesTest >> setUp [

	super setUp.
	previousFolder := PCGameServer pagesFolder.
	PCGameServer pagesFolder: self class newPagesFolder.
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

	#( '/' '/host' '/backstage' ) do: [ :each |
		self assert: (self get: each) contents equals: 'the page' ].
	self
		assert: (self get: '/assets/app.js') contents
		equals: 'the script'.
	self
		assert: (self get: '/assets/app.js') contentType
		equals: ZnMimeType applicationJavascript.
	#( '/assets/missing.js' '/projection' ) do: [ :each |
		self assert: (self get: each) code equals: 404 ]
]

{ #category : 'tests' }
PCPagesTest >> testServesTwentyPhonesThatKeepTheirConnectionsOpen [
	"Each phone keeps 2 connections open, such as its WebSocket and one for the files"

	| clients codes |
	clients := (1 to: 40) collect: [ :each |
			           ZnClient new
				           url: 'http://localhost:18200/';
				           enforceHttpSuccess: false;
				           yourself ].
	[
		codes := clients collect: [ :each |
				         each get.
				         each response code ].
		self assert: codes asSet equals: #( 200 ) asSet ] ensure: [
		clients do: [ :each | each close ] ]
]
