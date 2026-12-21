"
I write the status page of the server as HTML: the answer first (ready or not), then the checks, the room left, the games in progress, the tests a game master can run, and the technical details.

## Responsibility:

- I write the page of a `PCServerStatus` and the login form shown before it.
- I only name the parts of the page. Their look is in `status.css`, in the pages folder (`PCGameServer class>>pagesFolder:`). Without that file the page is plain but complete, because it must work when the pages folder is broken.

## Collaborators:

- `PCCoordinator` serves me at `/status`.
- `PCServerStatus` gives the checks, resources, games and facts I show, and the report that a game master copies.

## Public API and Key Messages

- `PCStatusPage release:` creates me.
- `loginPage:` answers the login form, with a message.
- `pageOf:token:` answers the page of a status, for the game master who has the token.

```
(PCStatusPage release: 'test') loginPage: 'Please log in.'
```

## Internal Representation

- `release`: the name of the running release. It is in the address of `status.css`, so that browsers load the file again after a deployment.

### Implementation Points

- Every state has a word and a mark besides its colour, for people who don't see the colours and for the page without its styles.
"
Class {
	#name : 'PCStatusPage',
	#superclass : 'Object',
	#instVars : [
		'release'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCStatusPage class >> release: aName [

	^ self new setRelease: aName
]

{ #category : 'private' }
PCStatusPage >> badge: aText ok: aBoolean [

	^ '<span class="badge ' , (self state: aBoolean) , '">'
	  , aText asHTMLString , '</span>'
]

{ #category : 'private' }
PCStatusPage >> banner: aTitle text: aText ok: aBoolean on: aStream [

	aStream
		<< '<section class="banner ';
		<< (self state: aBoolean);
		<< '">';
		<< (self mark: aBoolean);
		<< '<div><h2>';
		<< aTitle asHTMLString;
		<< '</h2><p>';
		<< aText asHTMLString;
		<< '</p></div></section>'
]

{ #category : 'private' }
PCStatusPage >> checksOf: aStatus on: aStream [

	aStream << '<section><h2>Checks</h2><div class="cards three">'.
	(aStatus checks reject: [ :each |
		 aStatus hasFullTest and: [ each == aStatus fullTest ] ]) do: [ :each |
			aStream
				<< '<article class="card check ';
				<< (self state: each isOk);
				<< '">';
				<< (self mark: each isOk);
				<< '<div><h3>';
				<< each name asHTMLString;
				<< '</h3><p>';
				<< each explanation asHTMLString;
				<< '</p></div>';
				<< (self
						 badge: (each isOk
								  ifTrue: [ 'OK' ]
								  ifFalse: [ 'Problem' ])
						 ok: each isOk);
				<< '</article>' ].
	aStream << '</div></section>'
]

{ #category : 'private' }
PCStatusPage >> detailsOf: aStatus on: aStream [
	"For whoever looks into a problem"

	aStream
	<< '<section><h2>Technical details</h2><div class="cards two">'.
	self facts: aStatus serverFacts titled: 'Server' on: aStream.
	self facts: aStatus versions titled: 'Versions' on: aStream.
	aStream
	<<
	'</div><article class="card errors"><h3>Errors of the last 24 hours</h3>'.
	aStatus recentErrors
		ifEmpty: [ aStream << '<p class="empty">None found in the logs</p>' ]
		ifNotEmpty: [ :lines |
				aStream << '<ul>'.
				lines do: [ :each |
						aStream
							<< '<li>';
							<< each asHTMLString;
							<< '</li>' ].
				aStream << '</ul>' ].
	aStream
		<<
			'</article><article class="card report"><h3>Report</h3><p>Everything on this page as text, to copy and send to the person who looks after the server.</p><details><summary>Show the report</summary><pre id="report">';
		<< aStatus report asHTMLString;
		<< '</pre></details></article></section>'
]

{ #category : 'private' }
PCStatusPage >> facts: associations titled: aTitle on: aStream [

	aStream
		<< '<article class="card facts"><h3>';
		<< aTitle;
		<< '</h3>'.
	associations
		ifEmpty: [
		aStream << '<p class="empty">Not found in the database</p>' ]
		ifNotEmpty: [
				aStream << '<dl>'.
				associations do: [ :each |
						aStream
							<< '<div><dt>';
							<< each key asHTMLString;
							<< '</dt><dd>';
							<< (each value ifEmpty: [ 'unknown' ]) asHTMLString;
							<< '</dd></div>' ].
				aStream << '</dl>' ].
	aStream << '</article>'
]

{ #category : 'private' }
PCStatusPage >> fullTestOf: aStatus on: aStream [

	self
		banner: (aStatus fullTest isOk
				 ifTrue: [ 'The full test passed' ]
				 ifFalse: [ 'The full test failed' ])
		text: aStatus fullTest explanation , '. Run at '
			, (aStatus fullTestTime printString copyFrom: 12 to: 16) , '.'
		ok: aStatus fullTest isOk
		on: aStream
]

{ #category : 'private' }
PCStatusPage >> gamesOf: aStatus on: aStream [

	aStream << '<section><h2>Games in progress</h2><div class="card">'.
	aStatus games
		ifEmpty: [ aStream << '<p class="empty">No game in progress</p>' ]
		ifNotEmpty: [
				aStream
				<<
				'<table><thead><tr><th>Game</th><th>Port</th><th>State</th></tr></thead><tbody>'.
				aStatus games do: [ :each |
						| answers |
						answers := (aStatus silentGames includes: each key) not.
						aStream
							<< '<tr><td><b>';
							<< each key asHTMLString;
							<< '</b></td><td>';
							<< each value printString;
							<< '</td><td>';
							<< (self
									 badge: (answers
											  ifTrue: [ 'Answering' ]
											  ifFalse: [ 'Not answering' ])
									 ok: answers);
							<< '</td></tr>' ].
				aStream << '</tbody></table>' ].
	aStream << '</div></section>'
]

{ #category : 'pages' }
PCStatusPage >> loginPage: aMessage [
	"The login form of the page, with what went wrong before"

	^ self page: 'login' with: [ :stream |
			  stream
				  <<
					  '<main class="login-box"><p class="logo">Planet C</p><h1>Status of the server</h1><form method="post" action="status"><label>Username <input name="login" required autocomplete="username" autocapitalize="none"></label><label>Password <input name="password" type="password" required autocomplete="current-password"></label><p class="message">';
				  << aMessage asHTMLString;
				  << '</p><button type="submit">Login</button></form></main>' ]
]

{ #category : 'private' }
PCStatusPage >> mark: aBoolean [

	^ aBoolean
		  ifTrue: [ '<span class="mark" aria-hidden="true">✓</span>' ]
		  ifFalse: [ '<span class="mark" aria-hidden="true">✗</span>' ]
]

{ #category : 'private' }
PCStatusPage >> page: aName with: aBlock [
	"The page whose body aBlock writes. aName tells status.css which page it is"

	^ String streamContents: [ :stream |
			  stream
				  <<
					  '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Planet C: status of the server</title><link rel="icon" href="favicon.ico"><link rel="stylesheet" href="status.css?';
				  << release urlEncoded;
				  << '"></head><body class="';
				  << aName;
				  << '">'.
			  aBlock value: stream.
			  stream << '</body></html>' ]
]

{ #category : 'pages' }
PCStatusPage >> pageOf: aStatus token: aToken [
	"The page of aStatus. Its tests send aToken, so that the game master stays logged in"

	^ self page: 'dashboard' with: [ :stream |
			  stream
			  <<
			  '<header><p class="logo">Planet C</p><h1>Status of the server</h1><a class="button" href="/">Back to games</a></header><main>'.
			  self verdictOf: aStatus on: stream.
			  aStatus hasFullTest ifTrue: [
				  self fullTestOf: aStatus on: stream ].
			  self checksOf: aStatus on: stream.
			  self resourcesOf: aStatus on: stream.
			  self gamesOf: aStatus on: stream.
			  self testsWith: aToken on: stream.
			  self detailsOf: aStatus on: stream.
			  stream
				  << '</main>';
				  << self script ]
]

{ #category : 'private' }
PCStatusPage >> resourcesOf: aStatus on: aStream [
	"One gauge per resource. The number inside is the share in use, which --used gives to status.css"

	aStream
	<< '<section><h2>Room on the server</h2><div class="cards four">'.
	aStatus resources do: [ :each |
			aStream
				<< '<article class="card gauge ';
				<< (each isKnown
						 ifTrue: [ self state: each isEnough ]
						 ifFalse: [ 'unknown' ]);
				<< '"><div class="ring" style="--used: ';
				<< (each isKnown
						 ifTrue: [ each usedPercent printString ]
						 ifFalse: [ '0' ]);
				<< '"><span>';
				<< (each isKnown
						 ifTrue: [ each usedPercent printString , '%' ]
						 ifFalse: [ '?' ]);
				<< ' <small>used</small></span></div><div><h3>';
				<< each name asHTMLString;
				<< '</h3><p>';
				<< each description capitalized asHTMLString;
				<< '</p>'.
			each needed > 0 ifTrue: [
					aStream
						<< '<p class="small">';
						<< each neededDescription asHTMLString;
						<< '</p>' ].
			aStream << '</div></article>' ].
	aStream << '</div></section>'
]

{ #category : 'private' }
PCStatusPage >> script [
	"Download from /app/speed for 5 seconds, with 6 requests at a time. Then send a message every 2 seconds on the WebSocket of /app/echo for a minute, and tell whether every one came back. The token goes in a header and in the first message of the WebSocket, never in an address, so that it does not reach the logs of the web server"

	^ '<script>
async function downloadSpeed(token) {
  const start = performance.now();
  const seconds = () => (performance.now() - start) / 1000;
  let bytes = 0;
  const download = async () => {
    while (seconds() < 5) {
      const response = await fetch("/app/speed", { headers: { Authorization: "Bearer " + token }, cache: "no-store", signal: AbortSignal.timeout(20000) });
      if (!response.ok) throw new Error("refused");
      const piece = await response.arrayBuffer();
      bytes += piece.byteLength;
    }
  };
  await Promise.all([1, 2, 3, 4, 5, 6].map(download));
  const speed = bytes * 8 / 1000000 / seconds();
  return speed.toFixed(speed < 10 ? 1 : 0) + " Mbit/s";
}

async function checkBrowser(button) {
  const out = document.getElementById("browser");
  const progress = document.getElementById("browser-progress");
  const token = button.dataset.token;
  button.disabled = true;
  out.className = "";
  out.textContent = "Measuring the speed...";
  let speed;
  try {
    speed = "Download speed: " + await downloadSpeed(token) + ".";
  } catch (error) {
    speed = "The download speed could not be measured.";
  }
  const url = new URL("/app/echo", location.href);
  url.protocol = url.protocol === "https:" ? "wss:" : "ws:";
  let opened = false, done = false, sent = 0, answered = 0, timer;
  const end = (ok, text) => {
    if (done) return;
    done = true;
    clearInterval(timer);
    ws.close();
    button.disabled = false;
    progress.hidden = true;
    out.className = ok ? "ok" : "problem";
    out.textContent = (ok ? "✓ " : "✗ ") + text + " " + speed;
  };
  progress.hidden = false;
  progress.value = 0;
  out.textContent = speed + " Checking the connection...";
  const ws = new WebSocket(url);
  ws.onopen = () => {
    opened = true;
    ws.send(token);
    timer = setInterval(() => {
      if (sent === 30) {
        if (answered === sent) end(true, "The connection stayed open for one minute and all " + sent + " messages came back.");
        else end(false, "Only " + answered + " of " + sent + " messages came back.");
        return;
      }
      sent++;
      ws.send("ping " + sent);
      progress.value = sent;
      out.textContent = speed + " Checking the connection... " + answered + " of " + sent + " messages came back.";
    }, 2000);
  };
  ws.onmessage = () => { answered++; };
  ws.onclose = () => end(false, opened
    ? "The connection closed after about " + (sent * 2) + " seconds."
    : "This browser could not open a connection to the server.");
}
</script>'
]

{ #category : 'initialization' }
PCStatusPage >> setRelease: aName [

	release := aName
]

{ #category : 'private' }
PCStatusPage >> state: aBoolean [
	"The class that status.css colours"

	^ aBoolean
		  ifTrue: [ 'ok' ]
		  ifFalse: [ 'problem' ]
]

{ #category : 'private' }
PCStatusPage >> testsWith: aToken on: aStream [
	"The two tests that a game master can run: a game on the server, and the connection of this browser"

	aStream
		<<
			'<section><h2>Test before a game</h2><div class="cards two"><article class="card test"><h3>The server</h3><p>Plays a complete test game with pretend players, 2 sessions of 5 rounds, then deletes it. It takes about 30 seconds.</p><form method="post" action="status" onsubmit="const button = this.querySelector(''button''); button.disabled = true; button.textContent = ''Running the full test...''"><input type="hidden" name="test" value="full"><input type="hidden" name="token" value="';
		<< aToken asHTMLString;
		<<
			'"><button type="submit">Run a full test</button></form></article><article class="card test"><h3>This browser</h3><p id="browser">Measures the speed of the internet here, then keeps a connection to the server open for one minute, as a game does. Run it on the Wi-Fi of the venue.</p><progress id="browser-progress" max="30" value="0" hidden></progress><button type="button" data-token="';
		<< aToken asHTMLString;
		<<
			'" onclick="checkBrowser(this)">Check this browser</button></article></div></section>'
]

{ #category : 'private' }
PCStatusPage >> verdictOf: aStatus on: aStream [
	"The answer that most game masters come for"

	| failed time |
	failed := aStatus failedChecks.
	time := (DateAndTime now printString copyFrom: 12 to: 16)
	        , ', time of the server'.
	self
		banner: (aStatus isReady
				 ifTrue: [ 'Everything is ready for a game' ]
				 ifFalse: [ 'There is a problem' ])
		text: (aStatus isReady
				 ifTrue: [
						 'All ' , aStatus checks size printString , ' checks passed at '
						 , time , '.' ]
				 ifFalse: [
						 failed size printString , ' of '
						 , aStatus checks size printString , ' checks failed at ' , time
						 , ': ' , (', ' join: (failed collect: [ :each | each name ]))
						 ,
						 '. Send a screenshot of this page, or the report at the bottom, to the person who looks after the server.' ])
		ok: aStatus isReady
		on: aStream
]
