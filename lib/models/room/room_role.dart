/// Role within a room.
enum RoomRole {
  /// Owner of the room — has full permissions.
  host,

  /// A user who joined someone else's room.
  participant;
}
