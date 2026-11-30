#pragma once

#include <godot_cpp/classes/box_shape3d.hpp>
#include <godot_cpp/classes/capsule_shape3d.hpp>
#include <godot_cpp/classes/character_body3d.hpp>
#include <godot_cpp/classes/collision_shape3d.hpp>
#include <godot_cpp/classes/physics_direct_space_state3d.hpp>
#include <godot_cpp/classes/physics_shape_query_parameters3d.hpp>
#include <godot_cpp/classes/world3d.hpp>

namespace fireteam {

inline void set_player_stance(godot::CollisionShape3D* collision, bool crouching) {
  const float height = crouching ? 1.1f : 1.8f;
  godot::Ref<godot::CapsuleShape3D> shape = collision->get_shape();
  if (shape->get_height() != height) {
    shape->set_height(height);
    collision->set_position({0, height / 2.0f, 0});
  }
}

inline bool has_standing_clearance(godot::CharacterBody3D* body) {
  godot::Ref<godot::BoxShape3D> shape;
  shape.instantiate();
  shape->set_size({0.6, 1.0, 0.6});
  godot::Ref<godot::PhysicsShapeQueryParameters3D> query;
  query.instantiate();
  query->set_shape(shape);
  godot::Transform3D transform = body->get_global_transform();
  transform.origin += godot::Vector3(0, 1.3, 0);
  query->set_transform(transform);
  query->set_collision_mask(1);
  return body->get_world_3d()->get_direct_space_state()->intersect_shape(query, 1).is_empty();
}

}  // namespace fireteam
