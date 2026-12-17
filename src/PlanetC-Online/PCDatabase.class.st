"
I am the PostgreSQL database where Planet C online keeps its long-term data: game masters, releases, games, players and rounds.

## Responsibility:

- I create the tables of Planet C online, and leave the ones that exist alone.
- I send SQL strings to the database, each one in one call, so that a string of several statements is saved completely or not at all.
- I keep one connection open, which does not repeat a failed query by itself.

## Collaborators:

- `P3Client` talks to PostgreSQL for me.
- `PCDatabaseSaver` sends me the SQL of the players and rounds of a game.

## Public API and Key Messages

- `PCDatabase url:` creates me, from a `psql://user:password@host:port/database` URL.
- `createSchema` creates the missing tables.
- `execute:` runs SQL, `query:` runs SQL and answers its `P3Result`.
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

{ #category : 'schema' }
PCDatabase >> createSchema [
	"Create the tables that do not exist yet. Every table has a unique key, so that inserts can ignore a row saved twice."

	self execute: '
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

CREATE TABLE IF NOT EXISTS games (
	id serial PRIMARY KEY,
	release_id integer NOT NULL REFERENCES releases,
	game_master_id integer NOT NULL REFERENCES game_masters,
	organisation text NOT NULL,
	description text NOT NULL,
	business_type text NOT NULL,
	game_type text NOT NULL,
	status text NOT NULL,
	created_at timestamptz NOT NULL DEFAULT now(),
	updated_at timestamptz NOT NULL DEFAULT now());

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
	PRIMARY KEY (round_id, player_id));'
]

{ #category : 'executing' }
PCDatabase >> execute: sql [

	self client execute: sql
]

{ #category : 'executing' }
PCDatabase >> query: sql [
	"Answer the P3Result of the last statement of sql"

	^ self client query: sql
]

{ #category : 'accessing' }
PCDatabase >> url: aString [

	url := aString
]
