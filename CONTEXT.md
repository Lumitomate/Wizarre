# Wizarre

A 2D local multiplayer action game for up to 4 players on one machine. Players control sorcerers who fight waves of enemies, collect power-ups, and visit a shop between levels.

## Characters

**Sorcerer**:
A player-controlled character. Each sorcerer has a color (Red, Green, Blue, Yellow), a set of lives, and three attack emplacements.
_Avoid_: Mage, Wizard, Spellcaster

**Enemy**:
A hostile creature that spawns in waves. When killed, it may drop items. Enemies take damage from player attacks.
_Avoid_: Monster, Mob, Foe

## Combat

**Attack Emplacement**:
One of three spell slots per sorcerer, each bound to a face button (ATK1, ATK2, ATK3) and to a Family (Fossil, Pure, Tainted). A receptacle is installed into it.
_Avoid_: Tube, Slot, Weapon

**Receptacle**:
The container installed into an attack emplacement: a frame holding the attack icon at its center, with four corner pixels showing its ammunition. Each receptacle carries one attack (an Element with its shared tier) and its own ammunition count; in the Cabin it travels on the conveyor chain.
_Avoid_: Tube, Pipe, Frame, Carrier

**Attack Family**:
The energy associated with an attack emplacement: Fossil, Pure, or Tainted. A fourth family, Green, is currently unused.
_Avoid_: Element (reserved for attack types), Color, Category, School

**Attack Type**:
The specific spell a sorcerer fires. There are 13 types across 4 elements: Fireball (F0), FireColumn (F1), FireWave (F2), FireMine (F3), IceBall (G1), IceSpike (G2), IceBlade (G3), LightRay (L1), LightTarget (L2), LightBow (L3), Carnivorous (P1), PlantBall (P2), PlantBrush (P3).
_Avoid_: Spell, Ability, Move

**Element**:
The group of attack types sharing the first letter of their type code (F, G, L, P). All attacks of the same element owned by a sorcerer share a tier. An attack and a power-up belong to an Element; only an emplacement belongs to a Family. The two are independent: a power-up of any element can be placed into any attack emplacement, whatever that emplacement's family.
_Avoid_: Family (reserved for emplacements), Type, Kind

**Attack Tier**:
The power level of an attack, from I (Bronze) to III (Gold). The tier is shared by every attack of the same element a sorcerer owns: collecting a second attack of an element upgrades the first one too. Higher tiers deal more damage or have larger area of effect.
_Avoid_: Level, Rank, Grade

**Ammunition**:
A limited resource that refills between levels. Each receptacle has its own ammunition count.
_Avoid_: Ammo (colloquial), Bullet, Charge

**Damage**:
Dealt to enemies or to the sorcerer. Reduces lives by the damage amount. A sorcerer with 0 lives dies.
_Avoid_: HP, Hit Points, Health

**Protection**:
The module that owns a sorcerer's damage state: invincibility windows, the damage cooldown, hit feedback (red flash, knockback, damage label), and the race between the dash protection and the damage cooldown. Lives are owned by the Sorcerer; the Protection module only reports hits to it.
_Avoid_: Shield, Defense, Invulnerability (reserved for the state)

**Invincibility**:
The state during which a sorcerer cannot be touched. Sources: the damage cooldown right after a hit, the dash itself, and the short window after a dash ends. While invincible, the sorcerer is "untouchable" — targeting attacks (Carnivorous) must not pick it as a prey. The Protection module decides when invincibility starts and ends.
_Avoid_: Immunity, Untouchable (as a noun), I-frames

**Lives**:
A sorcerer's remaining survivability. Starts at 3. Reaching 0 means death.
_Avoid_: Hearts, Life Points

**Dash**:
A short burst of speed that makes the sorcerer briefly invincible and lets it pass through enemies and other players. Dashing also cancels an ongoing aiming action (LightBow, LightTarget).
_Avoid_: Sprint, Rush, Roll

**Dust**:
The module that renders the sorcerer's contact smoke (puffs at landing, takeoff, wall slide start, and wall jump; continuous emission during a wall slide). The Sorcerer reports the contact event and its geometry (feet/wall position); the Dust module decides the visuals: threshold, fan, surface tinting.
_Avoid_: Smoke, Particles, Dust Cloud (for a single particle)

## Progression

**Run**:
A single complete playthrough: Homepage → Level → Shop → Level → ... until all sorcerers are dead.
_Avoid_: Game, Session, Playthrough

**Level**:
A combat arena containing enemies, obstacles, and a portal to the shop. Each level requires killing a target number of enemies before the exit opens.
_Avoid_: Stage, Wave, Arena

**Wave**:
The combat stages of a run as numbered on screen with roman numerals (I, II, III...). The first level shows I. The boss fight occupies the fifth slot: it follows the shop visited after wave IV, and the numbering resumes at VI after the boss.
_Avoid_: using Wave as a synonym of Level (a wave is a number on screen, a level is a place)

**Shop**:
A rest area between levels where sorcerers can change their attack types and tiers. Access is automatic when the level's enemy quota is met.
_Avoid_: Store, Merchant, Upgrade Shop

**Shophands**:
The 3-4 player shop: a randomly chosen sorcerer (the Decider) is locked at the top with three pressure plates and closing hands, and sends the visit's single item to one of the other sorcerers, each locked in a side box. The exit door opens only once the item is caught.
_Avoid_: Hand Shop, Gift Shop

**Decider**:
The sorcerer randomly chosen at each Shophands visit to decide who receives the shop's single item. The Decider never receives the item.
_Avoid_: Chooser, Dealer, Giver

**Power-up**:
An item dropped by enemies or placed in the shop, carrying a single attack type (hence an Element — never a Family). Collecting it changes a sorcerer's attack configuration; it can be assigned to any of the sorcerer's three attack emplacements.
_Avoid_: Pickup, Bonus, Collectible

**Cabin**:
The shop fixture that replaces the glass Bubble. A sorcerer locks inside, chooses an attack emplacement, and the shop's power-up is installed into it. The cabin holds a power-up while unused, and is inert once consumed.
Naming: the node instantiated in the shop scenes is `Bubble2`; its internal root (scene `bubble_cabine.tscn`, script `cabin.gd`) is named `BubbleCabine`. A shop script that looks for `BubbleCabine` from the scene root gets `null` — look up `Bubble2` instead.
_Avoid_: Bubble V2, Bulle, Machine

Structure détaillée des nœuds de la cabine : `docs/agents/cabine.md`.

## World

**Controller**:
A gamepad connected to the machine. Each controller spawns one sorcerer. Up to 4 controllers supported.
_Avoid_: Joystick, Pad, Gamepad

**Homepage**:
The title screen where players connect controllers before starting a run.
_Avoid_: Title, Menu, Lobby

**Door**:
An animated barrier that opens when a condition is met (time elapsed, friendship meter full, or no damage taken). Passing through it triggers the next event.
_Avoid_: Gate, Portal, Exit

## State

**State**:
A sorcerer's current animation/movement state: Idle, Run, Jump, Fall, or Attack.
_Avoid_: Mode, Phase, Pose