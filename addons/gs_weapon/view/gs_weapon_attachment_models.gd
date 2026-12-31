class_name GSWeaponAttachmentModels
extends RefCounted

## Puts the models of a fitting on a weapon model: each attachment's [member GSWeaponAttachment.model]
## goes under the node named `socket_<mount>` (the family's socket name). Pure presentation; a weapon with no such node shows nothing.

const SOCKET_PREFIX := "socket_"
const _META := &"gs_attachment_model"


## Replaces what an earlier call placed under [param weapon_model]; returns how many models it placed.
static func dress(weapon_model: Node, catalogue: GSWeaponAttachments, fitting: GSWeaponFitting) -> int:
	return ClassDB.class_call_static(&"GSSimRigHooks", &"attachment_models", weapon_model, catalogue, fitting)


