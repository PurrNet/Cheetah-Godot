## Controls which players receive simulated entities and components (server-enforced state hiding).
## All methods run inside simulated code; hidden components and entities are withheld on the wire
## for players outside the audience.
class_name Visibility
extends RefCounted

## Creates a match-owned shared visibility group with the given initial audience.
static func create_group(_audience: Audience) -> VisibilityGroup:
	return VisibilityGroup.new()

## Updates the live audience of an existing visibility group for every entity and component referencing it.
static func update_group(_group: VisibilityGroup, _audience: Audience) -> void:
	pass

## Destroys a shared visibility group. Entities still referencing it remain hidden rather than becoming public.
static func destroy_group(_group: VisibilityGroup) -> void:
	pass

## Sets an entity's entity-level visibility group. Only players in the group receive the entity.
static func set_group(_target: Node, _group: VisibilityGroup) -> void:
	pass

## Restricts a specific simulated script/component on an entity to an [Audience] or [VisibilityGroup].
## Example: [code]Visibility.set_component(self, SecretVault, Audience.only(owner_id))[/code]
static func set_component(_target: Node, _component_class: Variant, _audience_or_group: Variant) -> void:
	pass

## Removes a per-component visibility restriction so the component follows the entity's audience again.
static func reset_component(_target: Node, _component_class: Variant) -> void:
	pass
