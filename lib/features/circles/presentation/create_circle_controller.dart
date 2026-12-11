import '../../../core/error/describe_error.dart';
import '../../../core/state/base_controller.dart';
import '../domain/circle.dart';
import '../domain/circle_repository.dart';

/// State of the create-circle form: the name, the friends to add, and the
/// submit. One controller per visit, so the form always starts empty.
class CreateCircleController extends BaseController {
  CreateCircleController(this._repository, {required this.ownerId});

  final CircleRepository _repository;

  /// The signed-in user, who owns the new circle.
  final String ownerId;

  List<CirclePerson> _friends = const [];
  bool _friendsLoaded = false;
  String _name = '';
  final Set<String> _selected = {};
  bool _submitting = false;
  String? _submitError;

  /// Friends who can be added.
  List<CirclePerson> get friends => _friends;

  bool get friendsLoaded => _friendsLoaded;

  String get name => _name;

  /// Why the name cannot be used yet, or `null`.
  String? get nameError => CircleRules.nameError(_name);

  int get selectionCount => _selected.length;

  bool isSelected(String friendId) => _selected.contains(friendId);

  bool get isSubmitting => _submitting;

  /// Why the last submit failed, kept apart from the friends' load [error].
  String? get submitError => _submitError;

  /// The name is all a circle needs; it can start with nobody else in it.
  bool get canSubmit => nameError == null && !_submitting;

  Future<void> load() => runAction(() async {
    _friends = await _repository.fetchFriends(ownerId);
    _friendsLoaded = true;
  });

  set name(String value) {
    if (value == _name) return;
    _name = value;
    notifySafely();
  }

  void toggle(String friendId) {
    if (!_selected.remove(friendId)) _selected.add(friendId);
    notifySafely();
  }

  /// Creates the circle and returns its id, or `null` when it failed (see
  /// [submitError]) or the form is not ready.
  Future<String?> submit() async {
    if (!canSubmit) return null;
    _submitting = true;
    _submitError = null;
    notifySafely();
    try {
      return await _repository.create(
        ownerId: ownerId,
        name: _name.trim(),
        memberIds: {..._selected},
      );
    } on Object catch (error) {
      _submitError = describeError(error);
      return null;
    } finally {
      _submitting = false;
      notifySafely();
    }
  }
}
