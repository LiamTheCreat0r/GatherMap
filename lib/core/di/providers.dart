import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../data/supabase/supabase_service.dart';
import '../../features/auth/presentation/auth_controller.dart';
import '../../features/chats/presentation/chat_controller.dart';
import '../../features/chats/presentation/message_controller.dart';
import '../../features/circles/presentation/circle_controller.dart';
import '../../features/circles/presentation/circle_member_controller.dart';
import '../../features/events/data/address_service.dart';
import '../../features/events/data/bring_list_mapper.dart';
import '../../features/events/data/bring_list_remote_data_source.dart';
import '../../features/events/data/bring_list_repository_impl.dart';
import '../../features/events/data/event_guest_mapper.dart';
import '../../features/events/data/event_guest_remote_data_source.dart';
import '../../features/events/data/event_guest_repository_impl.dart';
import '../../features/events/data/event_mapper.dart';
import '../../features/events/data/event_remote_data_source.dart';
import '../../features/events/data/event_repository_impl.dart';
import '../../features/events/domain/address_search.dart';
import '../../features/events/domain/bring_list_repository.dart';
import '../../features/events/domain/event_guest_repository.dart';
import '../../features/events/domain/event_repository.dart';
import '../../features/events/presentation/bring_list_controller.dart';
import '../../features/events/presentation/event_controller.dart';
import '../../features/events/presentation/event_guest_controller.dart';
import '../../features/friends/data/friend_mapper.dart';
import '../../features/friends/data/friend_remote_data_source.dart';
import '../../features/friends/data/friend_repository_impl.dart';
import '../../features/friends/domain/friend_repository.dart';
import '../../features/friends/presentation/blocked_user_controller.dart';
import '../../features/friends/presentation/friend_controller.dart';
import '../../features/invitations/data/event_invite_mapper.dart';
import '../../features/invitations/data/event_invite_remote_data_source.dart';
import '../../features/invitations/data/event_invite_repository_impl.dart';
import '../../features/invitations/domain/event_invite_repository.dart';
import '../../features/invitations/presentation/event_invitation_controller.dart';
import '../../features/profile/presentation/profile_controller.dart';

/// The concrete implementations the app runs against.
///
/// Constructing this wires object graphs together but performs no I/O: the
/// [SupabaseService] resolves its client on first query, so the whole app can
/// be assembled before `Supabase.initialize` runs (and in tests, where it
/// never runs).
class AppDependencies {
  /// [eventRepository], [eventGuestRepository], [bringListRepository],
  /// [eventInviteRepository] and [friendRepository] replace the
  /// Supabase-backed ones, so widget tests can mount the real provider scope
  /// on in-memory fakes.
  AppDependencies({
    SupabaseService? service,
    EventRepository? eventRepository,
    EventGuestRepository? eventGuestRepository,
    BringListRepository? bringListRepository,
    EventInviteRepository? eventInviteRepository,
    FriendRepository? friendRepository,
  }) : _service = service ?? SupabaseService() {
    this.eventRepository =
        eventRepository ??
        SupabaseEventRepository(
          EventRemoteDataSource(_service),
          const EventMapper(),
        );
    this.eventGuestRepository =
        eventGuestRepository ??
        SupabaseEventGuestRepository(
          EventGuestRemoteDataSource(_service),
          const EventGuestMapper(),
        );
    this.bringListRepository =
        bringListRepository ??
        SupabaseBringListRepository(
          BringListRemoteDataSource(_service),
          const BringListMapper(),
        );
    this.eventInviteRepository =
        eventInviteRepository ??
        SupabaseEventInviteRepository(
          EventInviteRemoteDataSource(_service),
          const EventInviteMapper(),
        );
    this.friendRepository =
        friendRepository ??
        SupabaseFriendRepository(
          FriendRemoteDataSource(_service),
          const FriendMapper(),
        );
  }

  final SupabaseService _service;

  /// The events feature's data contract, implemented over Supabase.
  late final EventRepository eventRepository;

  /// Guests and organiser lookup for the event detail sheet.
  late final EventGuestRepository eventGuestRepository;

  /// The event bring-list ("qui ramène quoi ?").
  late final BringListRepository bringListRepository;

  /// Friends and circles for the invite page shown after creating an event.
  late final EventInviteRepository eventInviteRepository;

  /// People search and the friend graph.
  late final FriendRepository friendRepository;

  /// Geocoder used by the create-event form.
  late final AddressSearch addressSearch = AddressService();
}

/// Wraps [child] in the provider scope the app expects.
///
/// `create` is lazy: a controller is only built when a widget first reads it,
/// so nothing is constructed at startup beyond the dependency graph itself.
Widget buildProviderScope({
  required Widget child,
  AppDependencies? dependencies,
}) {
  final deps = dependencies ?? AppDependencies();

  return MultiProvider(
    providers: [
      Provider<AddressSearch>.value(value: deps.addressSearch),
      Provider<EventInviteRepository>.value(value: deps.eventInviteRepository),
      ChangeNotifierProvider(create: (_) => AuthController()),

      // The profile cache is not per-table: it follows the session, so it is a
      // proxy over AuthController — `syncSession` loads the row on a sign-in
      // and clears it on a sign-out. `AuthGate` is what calls
      // `AuthController.initialize` to restore the persisted session.
      ChangeNotifierProxyProvider<AuthController, ProfileController>(
        create: (_) => ProfileController(),
        update: (_, auth, profile) => profile!..syncSession(auth.userId),
      ),

      ChangeNotifierProvider(
        create: (_) => EventController(deps.eventRepository),
      ),
      ChangeNotifierProvider(
        create: (_) => EventGuestController(deps.eventGuestRepository),
      ),
      ChangeNotifierProvider(
        create: (_) => BringListController(deps.bringListRepository),
      ),
      ChangeNotifierProvider(create: (_) => EventInvitationController()),
      ChangeNotifierProvider(create: (_) => CircleController()),
      ChangeNotifierProvider(create: (_) => CircleMemberController()),
      ChangeNotifierProvider(create: (_) => ChatController()),
      ChangeNotifierProvider(create: (_) => MessageController()),
      // Same shape as the profile: the friend graph belongs to the signed-in
      // user, so it follows AuthController and reloads on a new session.
      ChangeNotifierProxyProvider<AuthController, FriendController>(
        create: (_) => FriendController(deps.friendRepository),
        update: (_, auth, friends) => friends!..syncSession(auth.userId),
      ),
      ChangeNotifierProvider(create: (_) => BlockedUserController()),
    ],
    child: child,
  );
}
