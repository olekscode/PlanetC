"
I am the PostgreSQL database where Planet C online keeps its long-term data: game masters, releases, games, players and rounds. I also check the passwords of the game masters.

## Responsibility:

- I create the tables of Planet C online, and leave the ones that exist alone.
- I send SQL strings to the database, each one in one call, so that a string of several statements is saved completely or not at all.
- I keep one connection open, which does not repeat a failed query by itself.

## Collaborators:

- `P3Client` talks to PostgreSQL for me.
- `PCDatabaseSaver` sends me the SQL of the players and rounds of a game.
- `PCGameMaster` is what I answer when a login and password match an active account.

## Public API and Key Messages

- `PCDatabase url:` creates me, from a `psql://user:password@host:port/database` URL.
- `createSchema` creates the missing tables.
- `execute:` runs SQL, `query:` runs SQL and answers its `P3Result`, and `query:with:` puts quoted values in place of `$1`, `$2`… first.
- `saveGameMaster:password:isAdmin:` creates an account or gives it a new password.
- `gameMasterLogin:password:` answers the `PCGameMaster` of an active account, or signals `PCLoginRefused`.
- `roundsSavedOf:`, `deleteGame:` and `firstAdministrator` serve the full test (`PCFullTest`): only its games are ever deleted.
- `close` closes my connection.

```
| database |
database := PCDatabase url: 'psql://planetc:planetc@localhost:55432/planetc_test'.
database createSchema.
(database query: 'SELECT count(*) FROM games') firstFieldOfFirstRecord.
database close
```

## Internal Representation

- `url`: the URL of the database, as a string.
- `client`: the `P3Client` of my connection, created when first needed.

### Implementation Points

- The P3 driver repeats a query after a network error, even with `retryCount: 0`. Every insert must therefore use `ON CONFLICT DO NOTHING` on a unique key, so that saving twice does no harm.
- No `BEGIN` and `COMMIT` in separate calls, and no prepared statements: they do not survive a reconnection.
- Passwords are bcrypt hashes made and checked by `pgcrypto`. The hashes copied from the original platform start with `$2y$`, which `pgcrypto` only reads as `$2a$`.
"
Class {
	#name : 'PCDatabase',
	#superclass : 'Object',
	#instVars : [
		'url',
		'client'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'sql' }
PCDatabase class >> deletionOfGame: anId [
	"The SQL that deletes a game and everything saved of it, in one transaction"

	^ 'BEGIN;
DELETE FROM transfers WHERE round_id IN (SELECT id FROM rounds WHERE game_id = {1});
DELETE FROM family_stocks WHERE round_id IN (SELECT id FROM rounds WHERE game_id = {1});
DELETE FROM harvesters WHERE round_id IN (SELECT id FROM rounds WHERE game_id = {1});
DELETE FROM cell_states WHERE round_id IN (SELECT id FROM rounds WHERE game_id = {1});
DELETE FROM timers WHERE round_id IN (SELECT id FROM rounds WHERE game_id = {1});
DELETE FROM rounds WHERE game_id = {1};
DELETE FROM players WHERE game_id = {1};
DELETE FROM games WHERE id = {1};
COMMIT' format: { anId printString }
]

{ #category : 'instance creation' }
PCDatabase class >> url: aString [

	^ self new
		  url: aString;
		  yourself
]

{ #category : 'accessing' }
PCDatabase >> client [

	^ client ifNil: [
			  client := P3Client new
				            url: url;
				            retryCount: 0;
				            timeout: 5;
				            yourself ]
]

{ #category : 'executing' }
PCDatabase >> close [

	client ifNotNil: [ client close ].
	client := nil
]

{ #category : 'games' }
PCDatabase >> createGame: aCode by: aGameMaster release: aReleaseName with: fields [
	"Store a new open game and answer its id. fields holds the organisation, description, businessType, gameType and isTest chosen by the game master"

	| records |
	records := (self
		            query:
			            'INSERT INTO games (code, release_id, game_master_id, organisation, description, business_type, game_type, is_test, status)
		SELECT $1, r.id, m.id, $4, $5, $6, $7, $8, ''open'' FROM releases r, game_masters m
		WHERE r.name = $2 AND m.login = $3 RETURNING id'
		            with: {
				            aCode.
				            aReleaseName.
				            aGameMaster login.
				            (fields at: 'organisation').
				            (fields at: 'description').
				            (fields at: 'businessType').
				            (fields at: 'gameType').
				            (fields at: 'isTest') }) records.
	records ifEmpty: [ self error: 'Unknown release ' , aReleaseName ].
	^ records first first
]

{ #category : 'schema' }
PCDatabase >> createSchema [
	"Create the tables that do not exist yet, and the columns added after a table was first created. Every table has a unique key, so that inserts can ignore a row saved twice. pgcrypto checks the passwords of game masters."

	self execute: '
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE IF NOT EXISTS game_masters (
	id serial PRIMARY KEY,
	login text NOT NULL UNIQUE,
	password_hash text NOT NULL,
	is_admin boolean NOT NULL DEFAULT false,
	disabled_at timestamptz,
	created_at timestamptz NOT NULL DEFAULT now(),
	updated_at timestamptz NOT NULL DEFAULT now());

CREATE TABLE IF NOT EXISTS releases (
	id serial PRIMARY KEY,
	name text NOT NULL UNIQUE,
	planetc text NOT NULL,
	cormas text NOT NULL,
	game_server text NOT NULL,
	pharo text NOT NULL,
	vm text NOT NULL,
	libraries text NOT NULL DEFAULT '''',
	created_at timestamptz NOT NULL DEFAULT now());

ALTER TABLE releases ADD COLUMN IF NOT EXISTS frontend text NOT NULL DEFAULT '''';

CREATE TABLE IF NOT EXISTS games (
	id serial PRIMARY KEY,
	code text NOT NULL UNIQUE,
	release_id integer NOT NULL REFERENCES releases,
	game_master_id integer NOT NULL REFERENCES game_masters,
	organisation text NOT NULL,
	description text NOT NULL,
	business_type text NOT NULL,
	game_type text NOT NULL,
	status text NOT NULL,
	created_at timestamptz NOT NULL DEFAULT now(),
	updated_at timestamptz NOT NULL DEFAULT now());

ALTER TABLE games ADD COLUMN IF NOT EXISTS is_test boolean NOT NULL DEFAULT false;

CREATE TABLE IF NOT EXISTS players (
	id serial PRIMARY KEY,
	game_id integer NOT NULL REFERENCES games,
	name text NOT NULL,
	role text NOT NULL CHECK (role IN (''family'', ''park manager'')),
	family integer,
	created_at timestamptz NOT NULL DEFAULT now(),
	UNIQUE (game_id, name));

CREATE TABLE IF NOT EXISTS rounds (
	id serial PRIMARY KEY,
	game_id integer NOT NULL REFERENCES games,
	session integer NOT NULL CHECK (session IN (1, 2)),
	number integer NOT NULL,
	started_at timestamptz,
	ended_at timestamptz NOT NULL,
	total_harvest integer NOT NULL,
	final_biomass integer NOT NULL,
	newborns integer NOT NULL,
	UNIQUE (game_id, session, number));

CREATE TABLE IF NOT EXISTS timers (
	round_id integer NOT NULL REFERENCES rounds,
	set_for text NOT NULL CHECK (set_for IN (''park manager'', ''families'')),
	seconds integer NOT NULL,
	set_at timestamptz NOT NULL,
	PRIMARY KEY (round_id, set_for));

CREATE TABLE IF NOT EXISTS cell_states (
	round_id integer NOT NULL REFERENCES rounds,
	cell integer NOT NULL,
	biomass integer NOT NULL,
	is_protected boolean NOT NULL,
	newborns integer NOT NULL,
	PRIMARY KEY (round_id, cell));

ALTER TABLE cell_states ADD COLUMN IF NOT EXISTS protection_changed_by_game_master boolean NOT NULL DEFAULT false;

CREATE TABLE IF NOT EXISTS harvesters (
	round_id integer NOT NULL REFERENCES rounds,
	player_id integer NOT NULL REFERENCES players,
	number integer NOT NULL,
	cell integer,
	biomass integer NOT NULL,
	moved_by_game_master boolean NOT NULL,
	PRIMARY KEY (round_id, player_id, number));

CREATE TABLE IF NOT EXISTS family_stocks (
	round_id integer NOT NULL REFERENCES rounds,
	player_id integer NOT NULL REFERENCES players,
	stock integer NOT NULL,
	PRIMARY KEY (round_id, player_id));

ALTER TABLE family_stocks ADD COLUMN IF NOT EXISTS deducted integer NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS transfers (
	round_id integer NOT NULL REFERENCES rounds,
	number integer NOT NULL,
	giver_id integer NOT NULL REFERENCES players,
	receiver_id integer NOT NULL REFERENCES players,
	units integer NOT NULL,
	transferred_at timestamptz NOT NULL,
	PRIMARY KEY (round_id, number));'
]

{ #category : 'executing' }
PCDatabase >> execute: sql [

	self client execute: sql
]

{ #category : 'game masters' }
PCDatabase >> firstAdministrator [
	"The administrator who made the first account, for the full test that runs after a deployment"

	| logins |
	logins := (self query:
		           'SELECT login FROM game_masters WHERE is_admin AND disabled_at IS NULL ORDER BY id LIMIT 1')
		          records.
	logins ifEmpty: [ self error: 'No administrator can log in' ].
	^ PCGameMaster login: logins first first isAdmin: true
]

{ #category : 'game masters' }
PCDatabase >> gameMasterLogin: login password: password [
	"Answer the game master whose active account has this login and password, or signal PCLoginRefused. Hashes copied from the original platform start with $2y$, which pgcrypto reads only as $2a$, the same algorithm. The prefixes are values because the SQL of query:with: cannot hold a dollar followed by a digit."

	| records |
	records := (self
		            query: 'SELECT login, is_admin FROM game_masters
		WHERE login = $1 AND disabled_at IS NULL
		AND regexp_replace(password_hash, $3, $4) = crypt($2, regexp_replace(password_hash, $3, $4))'
		            with: {
				            login.
				            password.
				            '^\$2y\$'.
				            '$2a$' }) records.
	records ifEmpty: [ PCLoginRefused signal: 'Wrong login or password' ].
	^ PCGameMaster
		  login: records first first
		  isAdmin: records first second
]

{ #category : 'games' }
PCDatabase >> hasGameCode: aCode [

	^ (self query: 'SELECT 1 FROM games WHERE code = $1' with: { aCode })
		  records notEmpty
]

{ #category : 'games' }
PCDatabase >> openGamesFor: aGameMaster [
	"Answer the open games that a game master may continue, newest first: theirs, or all of them for an administrator. Each is an array: code, organisation, description, business type, game type, login of its creator, whether it is a test"

	^ (self
		   query:
			   'SELECT g.code, g.organisation, g.description, g.business_type, g.game_type, m.login, g.is_test
		FROM games g JOIN game_masters m ON m.id = g.game_master_id
		WHERE g.status = ''open'' AND ($2 OR m.login = $1)
		ORDER BY g.created_at DESC'
		   with: {
				   aGameMaster login.
				   aGameMaster isAdmin }) records
]

{ #category : 'executing' }
PCDatabase >> query: sql [
	"Answer the P3Result of the last statement of sql"

	^ self client query: sql
]

{ #category : 'executing' }
PCDatabase >> query: sql with: values [
	"Answer the P3Result of sql, with $1, $2… replaced by the values, quoted. The values are put into the SQL string here, not sent apart in a prepared statement, which would not survive a reconnection."

	^ self query: ((P3FormattedStatement new
			    sql: sql;
			    yourself) bind: values)
]

{ #category : 'games' }
PCDatabase >> roundsSavedOf: aCode [

	^ (self
		   query:
		   'SELECT count(*) FROM rounds r JOIN games g ON g.id = r.game_id WHERE g.code = $1'
		   with: { aCode }) firstFieldOfFirstRecord
]

{ #category : 'game masters' }
PCDatabase >> saveGameMaster: login password: password isAdmin: aBoolean [
	"Create the account of a game master, or give it a new password and role. The password is stored as a bcrypt hash of cost 10, like those of the original platform."

	self
		query: 'INSERT INTO game_masters (login, password_hash, is_admin)
		VALUES ($1, crypt($2, gen_salt(''bf'', 10)), $3)
		ON CONFLICT (login) DO UPDATE
		SET password_hash = EXCLUDED.password_hash, is_admin = EXCLUDED.is_admin, updated_at = now()'
		with: {
				login.
				password.
				aBoolean }
]

{ #category : 'releases' }
PCDatabase >> saveRelease: aName versions: aDictionary [
	"Store a release, with the versions of planetc, frontend, cormas, game_server, pharo, vm and libraries in aDictionary. A release already stored keeps its versions, so that starting it again does no harm"

	self
		query:
			'INSERT INTO releases (name, planetc, frontend, cormas, game_server, pharo, vm, libraries)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8) ON CONFLICT (name) DO NOTHING'
		with: { aName }
			,
				(#( 'planetc' 'frontend' 'cormas' 'game_server' 'pharo' 'vm' 'libraries' )
					 collect: [ :key | aDictionary at: key ])
]

{ #category : 'accessing' }
PCDatabase >> url: aString [

	url := aString
]
