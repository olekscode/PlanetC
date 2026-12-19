"
I tell whether the server of Planet C online is ready for a game, as a game master reads it the night before: six checks in plain words, then a technical record for whoever looks into a problem.

## Responsibility:

- I check the accounts, the database, the room for new games, the last backup, the HTTPS certificate and the games in progress, each against a fixed limit.
- I gather the technical record: versions of the release, memory, disk, processor, games and their ports, recent errors of the journal. Never a password or a key.
- I give the whole status as plain text, which a game master copies and sends.

## Collaborators:

- `PCCoordinator` gives me what it knows: its database, its games folder and running games, its ports, its release, the backups folder and the address of the site. It shows me on its status page.
- `PCCheck` holds the result of one check, and `PCResource` what is free of the memory, disk, processor and game ports.
- `PCStatusPage` shows me as a web page.
- The shell of the server (through `LibC`) gives the facts of the machine; on another system they read as unknown.

## Public API and Key Messages

- `PCServerStatus of: aCoordinator` creates me, for one page: my checks and facts are read once, when first asked.
- `checks`, `failedChecks`, `isReady`, `report`. The facts behind them: `resources`, `games`, `silentGames`, `versions`, `serverFacts`, `recentErrors`. `runFullTestBy:` adds a full test, first; `hasFullTest`, `fullTest` and `fullTestTime` give its result. Each check also on its own: `accountsCheck`, `databaseCheck`, `roomCheck`, `backupCheck`, `certificateCheck`, `gamesCheck`.

```
(PCServerStatus of: aCoordinator) report
```

## Internal Representation

- `coordinator`: the `PCCoordinator` I describe.
- `checks`: the array of `PCCheck`, once made. The other facts are kept in the same way, so that the page and the report agree.
- `fullTest`, `fullTestTime`: the result of a full test and when it ran, if one was asked for.

### Implementation Points

- The limits: 1 GB of free memory, 5 GB of free disk and 10 free game ports, a backup less than 26 hours old, a certificate with at least 14 days left.
- The age of a backup comes from its file name, written by `bin/backup` of the deploy repo in the local time of the server.
- The certificate is read from the site itself with `openssl` (OpenSSL 3, for `-dateopt`), because only root can read its files.
- Shell commands block the image while they run, so each is short, and those that wait on the network or the journal stop after 5 seconds.
"
Class {
	#name : 'PCServerStatus',
	#superclass : 'Object',
	#instVars : [
		'coordinator',
		'checks',
		'fullTest',
		'fullTestTime',
		'resources',
		'games',
		'silentGames',
		'versions',
		'serverFacts',
		'recentErrors'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCServerStatus class >> of: aCoordinator [

	^ self new setCoordinator: aCoordinator
]

{ #category : 'checks' }
PCServerStatus >> accountsCheck [
	"Game masters can log in when at least one active administrator exists"

	| counts |
	counts := [
		          (coordinator database query:
			           'SELECT count(*), count(*) FILTER (WHERE is_admin) FROM game_masters WHERE disabled_at IS NULL')
			          records first ]
		          on: Error
		          do: [
				          ^ PCCheck
					            name: 'Accounts'
					            ok: false
					            explanation:
					            'Could not read the accounts: the database does not answer' ].
	^ PCCheck
		  name: 'Accounts'
		  ok: counts second > 0
		  explanation: (counts second > 0
				   ifTrue: [
						   counts first printString , ' game masters can log in, '
						   , counts second printString , ' of them administrators' ]
				   ifFalse: [ 'No administrator can log in' ])
]

{ #category : 'private' }
PCServerStatus >> answersOn: aPort [

	^ [
		  ZnClient new
			  beOneShot;
			  timeout: 2;
			  get: 'http://127.0.0.1:' , aPort printString , '/'.
		  true ]
		  on: NetworkError
		  do: [ false ]
]

{ #category : 'checks' }
PCServerStatus >> backupCheck [
	"The newest backup is less than 26 hours old"

	| times hours |
	times := coordinator backups exists
		         ifTrue: [
				         (coordinator backups files select: [ :each |
						          (each basename beginsWith: 'planetc-') and: [
							          each basename endsWith: '.sql.gz' ] ]) collect: [
					         :each | self timeOfBackup: each basename ] ]
		         ifFalse: [ #(  ) ].
	times ifEmpty: [
			^ PCCheck
				  name: 'Last backup'
				  ok: false
				  explanation: 'No backup in ' , coordinator backups fullName ].
	hours := (DateAndTime now - times max) asSeconds // 3600.
	^ PCCheck
		  name: 'Last backup'
		  ok: hours < 26
		  explanation: (hours < 26
				   ifTrue: [ 'Last backup ' , hours printString , ' hours ago' ]
				   ifFalse: [ 'No backup for ' , hours printString , ' hours' ])
]

{ #category : 'checks' }
PCServerStatus >> certificateCheck [
	"The HTTPS certificate of the address has at least 14 days left. It is read from the server itself, because only root can read its files"

	| end days |
	end := [
		       DateAndTime fromString: ((self shell:
				         'echo | timeout 5 openssl s_client -connect '
				         , coordinator address , ':443 -servername '
				         , coordinator address
				         ,
				         ' 2>/dev/null | openssl x509 -noout -enddate -dateopt iso_8601')
				        copyAfter: $=) ]
		       on: Error
		       do: [
				       ^ PCCheck
					         name: 'Certificate'
					         ok: false
					         explanation:
					         'Could not read the certificate of '
					         , coordinator address ].
	days := (end - DateAndTime now) asSeconds // 86400.
	^ PCCheck
		  name: 'Certificate'
		  ok: days >= 14
		  explanation:
			  'The certificate of ' , coordinator address , ' is valid for '
			  , days printString , ' more days'
]

{ #category : 'checks' }
PCServerStatus >> checks [
	"The checks of the server, in the order of the page. They are made once, when first asked"

	^ checks ifNil: [
			  checks := {
				            self accountsCheck.
				            self databaseCheck.
				            self roomCheck.
				            self backupCheck.
				            self certificateCheck.
				            self gamesCheck } ]
]

{ #category : 'checks' }
PCServerStatus >> databaseCheck [
	"The database answers, and no game keeps results that could not be saved yet"

	| answers waiting |
	answers := [
		           coordinator database query: 'SELECT 1'.
		           true ]
		           on: Error
		           do: [ false ].
	answers ifFalse: [
			^ PCCheck
				  name: 'Database'
				  ok: false
				  explanation: 'The database does not answer' ].
	waiting := coordinator folder files count: [ :each |
		           each basename endsWith: '.pending.ston' ].
	^ PCCheck name: 'Database' ok: waiting = 0 explanation: (waiting = 0
			   ifTrue: [ 'The database answers and every result is saved' ]
			   ifFalse: [
			   waiting printString , ' games have results waiting to be saved' ])
]

{ #category : 'checks' }
PCServerStatus >> failedChecks [

	^ self checks reject: [ :each | each isOk ]
]

{ #category : 'checks' }
PCServerStatus >> fullTest [

	self hasFullTest ifFalse: [ self error: 'No full test was run' ].
	^ fullTest
]

{ #category : 'checks' }
PCServerStatus >> fullTestTime [

	self hasFullTest ifFalse: [ self error: 'No full test was run' ].
	^ fullTestTime
]

{ #category : 'facts' }
PCServerStatus >> games [
	"The games in progress, as associations from their code to their port"

	^ games ifNil: [
			  games := coordinator runningGames associations sorted: [ :a :b |
				           a key <= b key ] ]
]

{ #category : 'checks' }
PCServerStatus >> gamesCheck [
	"Every game the coordinator counts as running answers on its port"

	self games ifEmpty: [
			^ PCCheck
				  name: 'Games in progress'
				  ok: true
				  explanation: 'No game in progress' ].
	^ PCCheck
		  name: 'Games in progress'
		  ok: self silentGames isEmpty
		  explanation: (self silentGames
				   ifEmpty: [
				   self games size printString , ' in progress, all answering' ]
				   ifNotEmpty: [
				   'Not answering: ' , (', ' join: self silentGames) ])
]

{ #category : 'checks' }
PCServerStatus >> hasFullTest [

	^ fullTest notNil
]

{ #category : 'checks' }
PCServerStatus >> isReady [

	^ self failedChecks isEmpty
]

{ #category : 'private' }
PCServerStatus >> line: aName is: aString on: aStream [

	aStream
		nextPutAll: aName;
		nextPutAll: ': ';
		nextPutAll: (aString ifEmpty: [ 'unknown' ]);
		lf
]

{ #category : 'private' }
PCServerStatus >> lines: associations on: aStream [

	associations do: [ :each |
		self line: each key is: each value on: aStream ]
]

{ #category : 'private' }
PCServerStatus >> numbersFrom: aCommand [
	"Answer the numbers that a shell command prints, none when it fails"

	^ (self shell: aCommand) substrings collect: [ :each | each asNumber ]
]

{ #category : 'facts' }
PCServerStatus >> recentErrors [
	"The last errors that the processes of Planet C logged in 24 hours, one per line"

	^ recentErrors ifNil: [
			  recentErrors := (self shell:
				                   'timeout 5 journalctl --user-unit ''planetc-*'' --since -24h --no-pager -o short-iso | grep -iE ''error|fail|not saved|exception'' | tail -20')
				                  lines ]
]

{ #category : 'report' }
PCServerStatus >> record [
	"The technical facts of the server, one per line, for whoever looks into a problem. Never a password or a key"

	^ String streamContents: [ :stream |
			  self lines: self serverFacts on: stream.
			  self resources do: [ :each |
				  self line: each name is: each description on: stream ].
			  self versions
				  ifEmpty: [
				  self line: 'Versions' is: 'not found in the database' on: stream ]
				  ifNotEmpty: [ self lines: self versions on: stream ].
			  self
				  line: 'Games in progress'
				  is: self games size printString
				  on: stream.
			  self games do: [ :each |
					  self
						  line: '  ' , each key
						  is: 'port ' , each value printString
							  , ((self silentGames includes: each key)
									   ifTrue: [ ', NOT answering' ]
									   ifFalse: [ ', answering' ])
						  on: stream ].
			  stream
				  nextPutAll: 'Recent errors (24 hours):';
				  lf.
			  (self recentErrors ifEmpty: [ #( 'none' ) ]) do: [ :each |
					  stream
						  nextPutAll: each;
						  lf ] ]
]

{ #category : 'report' }
PCServerStatus >> report [
	"The whole status as plain text, which a game master copies and sends"

	^ String streamContents: [ :stream |
			  stream
				  nextPutAll: (self isReady
						   ifTrue: [ 'Everything is ready for a game' ]
						   ifFalse: [ 'There is a problem' ]);
				  lf;
				  lf.
			  self checks do: [ :each |
					  stream
						  print: each;
						  lf ].
			  stream
				  lf;
				  nextPutAll: 'Technical record, ';
				  nextPutAll: (DateAndTime now printString first: 19);
				  lf;
				  nextPutAll: self record ]
]

{ #category : 'facts' }
PCServerStatus >> resources [
	"What new games need on the server: memory, disk, processor and game ports. A game uses about 125 MB"

	^ resources ifNil: [
			  | ports |
			  ports := coordinator ports size.
			  resources := {
				               (PCResource
					                name: 'Memory'
					                unit: 'GB'
					                needed: 1
					                amounts:
						                ((self numbersFrom:
							                  'free -m | awk ''/^Mem:/ { print $7, $2 }''')
							                 collect: [ :each | each / 1024 ])).
				               (PCResource
					                name: 'Disk'
					                unit: 'GB'
					                needed: 5
					                amounts:
						                ((self numbersFrom:
							                  'df -Pm ' , coordinator folder fullName
							                  , ' | awk ''NR == 2 { print $4, $2 }''')
							                 collect: [ :each | each / 1024 ])).
				               (PCResource
					                name: 'Processor'
					                unit: 'cores'
					                needed: 0
					                amounts: (self numbersFrom:
							                 'awk -v cores="$(nproc)" ''{ free = cores - $1; print (free > 0 ? free : 0), cores }'' /proc/loadavg')).
				               (PCResource
					                name: 'Game ports'
					                unit: 'ports'
					                needed: 10
					                amounts: {
							                (ports - self games size).
							                ports }) } ]
]

{ #category : 'checks' }
PCServerStatus >> roomCheck [
	"There is room for new games when enough memory, disk and game ports are free"

	| memory ports missing |
	memory := self resources first.
	ports := self resources last.
	missing := self resources reject: [ :each |
		           each isEnough or: [ each needed = 0 ] ].
	^ PCCheck
		  name: 'Room for new games'
		  ok: missing isEmpty
		  explanation: (missing
				   ifEmpty: [
						   'Room for about '
						   , (memory free * 1024 // 125 min: ports free) printString
						   , ' more games' ]
				   ifNotEmpty: [
						   '. ' join: (missing collect: [ :each |
								    each name , ': ' , each description , '. '
								    , each neededDescription ]) ])
]

{ #category : 'checks' }
PCServerStatus >> runFullTestBy: aGameMaster [
	"Run a full test as aGameMaster, before the other checks, and show its result first"

	fullTest := (PCFullTest of: coordinator by: aGameMaster) run.
	fullTestTime := DateAndTime now.
	checks := { fullTest } , self checks
]

{ #category : 'facts' }
PCServerStatus >> serverFacts [
	"The technical facts of the server, as associations from their name to their value, which is empty when it could not be read"

	^ serverFacts ifNil: [
			  serverFacts := {
				                 ('Release' -> coordinator release).
				                 ('Address' -> coordinator address).
				                 ('Coordinator started'
				                  -> (coordinator startedAt printString first: 19)).
				                 ('Server up' -> (self shell: 'uptime -p')).
				                 ('Load over 1, 5 and 15 minutes'
				                  ->
				                  (self shell: 'cut -d " " -f 1-3 /proc/loadavg')).
				                 ('Pharo processes'
				                  ->
				                  (self shell:
					                   'pgrep -c -u "$(id -u)" -f PlanetC.image')) } ]
]

{ #category : 'initialization' }
PCServerStatus >> setCoordinator: aCoordinator [

	coordinator := aCoordinator
]

{ #category : 'private' }
PCServerStatus >> shell: aCommand [
	"Answer what a shell command prints, without its errors. The image waits for it, so it must be short"

	^ (LibC resultOfCommand: aCommand , ' 2>/dev/null') trimBoth
]

{ #category : 'facts' }
PCServerStatus >> silentGames [
	"The codes of the games in progress that do not answer on their port"

	^ silentGames ifNil: [
			  silentGames := (self games reject: [ :each |
				                  self answersOn: each value ]) collect: [ :each |
				                 each key ] ]
]

{ #category : 'private' }
PCServerStatus >> timeOfBackup: aName [
	"Answer when bin/backup made the file aName, such as planetc-2026-12-18-1453.sql.gz, in the local time of the server"

	| digits |
	digits := aName copyFrom: 9 to: 23.
	^ DateAndTime
		  year: (digits copyFrom: 1 to: 4) asNumber
		  month: (digits copyFrom: 6 to: 7) asNumber
		  day: (digits copyFrom: 9 to: 10) asNumber
		  hour: (digits copyFrom: 12 to: 13) asNumber
		  minute: (digits copyFrom: 14 to: 15) asNumber
		  second: 0
]

{ #category : 'facts' }
PCServerStatus >> versions [
	"The versions of the running release, as associations from what they are to the version. Empty when the database does not know the release"

	^ versions ifNil: [
			  | records |
			  records := [
				             (coordinator database
					              query:
					              'SELECT planetc, frontend, cormas, game_server, pharo, vm, libraries FROM releases WHERE name = $1'
					              with: { coordinator release }) records ]
				             on: Error
				             do: [ #(  ) ].
			  versions := records ifEmpty: [ #(  ) ] ifNotEmpty: [
					              #( 'PlanetC' 'Frontend' 'Cormas' 'Game server'
					                 'Pharo' 'Virtual machine' 'Libraries' )
						              with: records first asArray
						              collect: [ :name :version | name -> version ] ] ]
]
