"
I am signaled when a game master cannot be let in: a wrong login or password, a disabled account, or a login cookie that is forged, damaged or expired.

## Responsibility:

- I stop a login, or a request that claims to come from a game master, before it does anything.
- I say why in my message text, for the log, but the pages show the same answer for every reason.

## Collaborators:

- `PCDatabase` signals me when a password does not match an active account.
- `PCLoginCookie` signals me when a cookie cannot be trusted.

## Public API and Key Messages

- `PCLoginRefused signal: 'Wrong login or password'`

```
[ database gameMasterLogin: 'pierre.bommel' password: 'wrong' ]
	on: PCLoginRefused
	do: [ :e | e messageText ]
```
"
Class {
	#name : 'PCLoginRefused',
	#superclass : 'Error',
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}
