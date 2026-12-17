Class {
	#name : 'BaselineOfPlanetC',
	#superclass : 'BaselineOf',
	#category : 'BaselineOfPlanetC',
	#package : 'BaselineOfPlanetC'
}

{ #category : 'baselines' }
BaselineOfPlanetC >> baseline: spec [

	<baseline>
	spec for: #common do: [
			spec
				baseline: 'P3' with: [
						spec
							repository:
								'github://svenvc/P3:52ee2e943208171194ec0fa5e0636ad9eea934f8';
							loads: #( 'core' ) ];
				package: 'PlanetC-Model';
				package: 'PlanetC-Model-Tests'
				with: [ spec requires: #( 'PlanetC-Model' ) ];
				package: 'PlanetC-Game'
				with: [ spec requires: #( 'PlanetC-Model' ) ];
				package: 'PlanetC-Online'
				with: [ spec requires: #( 'PlanetC-Game' 'P3' ) ];
				package: 'PlanetC-Online-Tests'
				with: [
				spec requires: #( 'PlanetC-Online' 'PlanetC-Model-Tests' ) ].
			spec
				group: 'default'
				with: #( 'PlanetC-Model' 'PlanetC-Model-Tests'
					   'PlanetC-Game' );
				group: 'online'
				with: #( 'PlanetC-Online' 'PlanetC-Online-Tests' ) ]
]
