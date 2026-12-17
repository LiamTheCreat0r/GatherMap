import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../data/supabase/supabase_service.dart';
import '../../features/auth/data/device_native_sign_in.dart';
import '../../features/auth/presentation/auth_controller.dart';
import '../../features/chats/data/chat_mapper.dart';
import '../../features/chats/data/chat_remote_data_source.dart';
import '../../features/chats/data/chat_repository_impl.dart';
import '../../features/chats/data/klipy_gif_search.dart';
import '../../features/chats/domain/chat_repository.dart';
import '../../features/chats/domain/gif.dart';
import '../../features/chats/presentation/chat_list_controller.dart';
import '../../features/circles/data/circle_mapper.dart';
import '../../features/circles/data/circle_remote_data_source.dart';
import '../../features/circles/data/circle_repository_impl.dart';
import '../../features/circles/domain/circle_repository.dart';
import '../../features/events/data/address_service.dart';
import '../../features/events/data/bring_list_mapper.dart';
import '../../features/events/data/bring_list_remote_data_source.dart';
import '../../features/events/data/bring_list_repository_impl.dart';
import '../../features/events/data/device_photo_picker.dart';
import '../../features/events/data/device_photo_saver.dart';
import '../../features/events/data/event_guest_mapper.dart';
import '../../features/events/data/event_guest_remote_data_source.dart';
import '../../features/events/data/event_guest_repository_impl.dart';
import '../../features/events/data/event_mapper.dart';
import '../../features/events/data/event_photo_mapper.dart';
import '../../features/events/data/event_photo_remote_data_source.dart';
import '../../features/events/data/event_photo_repository_impl.dart';
import '../../features/events/data/event_remote_data_source.dart';
import '../../features/events/data/event_repository_impl.dart';
import '../../features/events/domain/address_search.dart';
import '../../features/events/domain/bring_list_repository.dart';
import '../../features/events/domain/event_guest_repository.dart';
import '../../features/events/domain/event_photo_repository.dart';
import '../../features/events/domain/event_repository.dart';
import '../../features/events/presentation/bring_list_controller.dart';
import '../../features/events/presentation/event_controller.dart';
import '../../features/events/presentation/event_guest_controller.dart';
import '../../features/events/presentation/event_photo_controller.dart';
import '../../features/events/presentation/event_type_filter.dart';
import '../../features/friends/data/friend_mapper.dart';
import '../../features/friends/data/friend_remote_data_source.dart';
import '../../features/friends/data/friend_repository_impl.dart';
import '../../features/friends/domain/friend_repository.dart';
import '../../features/friends/presentation/friend_controller.dart';
import '../../features/invitations/data/event_invite_mapper.dart';
import '../../features/invitations/data/event_invite_remote_data_source.dart';
import '../../features/invitations/data/event_invite_repository_impl.dart';
import '../../features/invitations/domain/event_invite_repository.dart';
import '../../features/invitations/presentation/event_invitation_controller.dart';
import '../../features/notifications/data/firebase_push_messaging.dart';
import '../../features/notifications/data/supabase_device_token_repository.dart';
import '../../features/notifications/domain/device_token_repository.dart';
import '../../features/notifications/domain/push_messaging.dart';
import '../../features/notifications/presentation/push_controller.dart';
import '../../features/profile/presentation/profile_controller.dart';
import '../../features/updates/data/github_release_repository.dart';
import '../../features/updates/data/ota_update_installer.dart';
import '../../features/updates/domain/update_installer.dart';
import '../../features/updates/domain/update_repository.dart';
import '../../features/updates/presentation/update_controller.dart';
import '../config/build_info.dart';

/// The concrete implementations the app runs against.
///
/// Constructing this wires object graphs together but performs no I/O: the
/// [SupabaseService] resolves its client on first query, so the whole app can
/// be assembled before `Supabase.initialize` runs (and in tests, where it
/// never runs).
class AppDependencies {
  /// [eventRepository], [eventGuestRepository], [bringListRepository],
  /// [eventPhotoRepository], [eventInviteRepository], [friendRepository],
  /// [chatRepository] and [circleRepository] replace the Supabase-backed
  /// ones, so widget tests can mount the real provider scope on in-memory
  /// fakes. [nativeSignIn] replaces the device's Google/Apple sheets,
  /// [photoPicker] / [photoSaver] the device's gallery and camera,
  /// [updateRepository] / [updateInstaller] GitHub and the `ota_update`
  /// plugin, [gifSearch] KLIPY, and [pushMessaging] / [deviceTokenRepository]
  /// / [pushPromptStore] Firebase, the token functions and the device storage.
  AppDependencies({
    NativeSignIn? nativeSignIn,
    SupabaseService? service,
    EventRepository? eventRepository,
    EventGuestRepository? eventGuestRepository,
    BringListRepository? bringListRepository,
    EventPhotoRepository? eventPhotoRepository,
    PhotoPicker? photoPicker,
    PhotoSaver? photoSaver,
    EventInviteRepository? eventInviteRepository,
    FriendRepository? friendRepository,
    ChatRepository? chatRepository,
    CircleRepository? circleRepository,
    UpdateRepository? updateRepository,
    UpdateInstaller? updateInstaller,
    GifSearch? gifSearch,
    PushMessaging? pushMessaging,
    DeviceTokenRepository? deviceTokenRepository,
    PushPromptStore? pushPromptStore,
  }) : _service = service ?? SupabaseService(),
       nativeSignIn = nativeSignIn ?? DeviceNativeSignIn(),
       photoPicker = photoPicker ?? DevicePhotoPicker(),
       photoSaver = photoSaver ?? devicePhotoSaver(),
       updateRepository = updateRepository ?? GitHubReleaseRepository(),
       updateInstaller = updateInstaller ?? const OtaUpdateInstaller(),
       gifSearch = gifSearch ?? KlipyGifSearch.fromEnvironment(),
       pushMessaging = pushMessaging ?? FirebasePushMessaging.fromEnvironment(),
       pushPromptStore = pushPromptStore ?? SharedPreferencesPushPromptStore() {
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
    this.eventPhotoRepository =
        eventPhotoRepository ??
        SupabaseEventPhotoRepository(
          EventPhotoRemoteDataSource(_service),
          const EventPhotoMapper(),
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
    this.chatRepository =
        chatRepository ??
        SupabaseChatRepository(
          ChatRemoteDataSource(_service),
          const ChatMapper(),
        );
    this.circleRepository =
        circleRepository ??
        SupabaseCircleRepository(
          CircleRemoteDataSource(_service),
          const CircleMapper(),
        );
    this.deviceTokenRepository =
        deviceTokenRepository ?? SupabaseDeviceTokenRepository(_service);
  }

  final SupabaseService _service;

  /// The device's own Google and Apple sign-in sheets. Builds without the
  /// Google client ids, and platforms without a sheet, fall back to the
  /// browser.
  final NativeSignIn nativeSignIn;

  /// The events feature's data contract, implemented over Supabase.
  late final EventRepository eventRepository;

  /// Guests and organiser lookup for the event detail sheet.
  late final EventGuestRepository eventGuestRepository;

  /// The event bring-list ("qui ramène quoi ?").
  late final BringListRepository bringListRepository;

  /// The photos shared on an event.
  late final EventPhotoRepository eventPhotoRepository;

  /// The device's gallery and camera, for adding event photos.
  final PhotoPicker photoPicker;

  /// Saves event photos to the device (a browser download on the web).
  final PhotoSaver photoSaver;

  /// Friends and circles for the invite page shown after creating an event.
  late final EventInviteRepository eventInviteRepository;

  /// People search and the friend graph.
  late final FriendRepository friendRepository;

  /// Conversations and messages: the Messages tab and the event chat.
  late final ChatRepository chatRepository;

  /// Creating and managing circles.
  late final CircleRepository circleRepository;

  /// The latest CI release, for the mandatory update check.
  final UpdateRepository updateRepository;

  /// Downloads an update and opens Android's installer.
  final UpdateInstaller updateInstaller;

  /// GIF search for the chat composer; `null` (no GIFs offered) when
  /// `KLIPY_API_KEY` is not set at build time.
  final GifSearch? gifSearch;

  /// The device's push channel (FCM on Android); [NoPushMessaging] when the
  /// `FIREBASE_*` defines are not set.
  final PushMessaging pushMessaging;

  /// Which devices the server sends the user's notifications to.
  late final DeviceTokenRepository deviceTokenRepository;

  /// Remembers that the notification permission was asked.
  final PushPromptStore pushPromptStore;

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
      Provider<ChatRepository>.value(value: deps.chatRepository),
      Provider<CircleRepository>.value(value: deps.circleRepository),
      Provider<GifSearch?>.value(value: deps.gifSearch),
      ChangeNotifierProvider(
        create: (_) => AuthController(nativeSignIn: deps.nativeSignIn),
      ),
      // Only release builds made by CI check (`BuildInfo.updatableBuildNumber`
      // is null everywhere else); `UpdateGate` runs the checks.
      ChangeNotifierProvider(
        create: (_) => UpdateController(
          deps.updateRepository,
          deps.updateInstaller,
          installedBuild: BuildInfo.updatableBuildNumber,
        ),
      ),

      // The profile cache is not per-table: it follows the session, so it is a
      // proxy over AuthController — `syncSession` loads the row on a sign-in
      // and clears it on a sign-out. `AuthGate` is what calls
      // `AuthController.initialize` to restore the persisted session.
      ChangeNotifierProxyProvider<AuthController, ProfileController>(
        create: (_) => ProfileController(),
        update: (_, auth, profile) => profile!..syncSession(auth.userId),
      ),

      ChangeNotifierProxyProvider<AuthController, EventController>(
        create: (_) => EventController(deps.eventRepository),
        update: (_, auth, events) => events!..syncSession(auth.userId),
      ),
      // One filter for the map and the Events tab, so both show the same
      // event types.
      ChangeNotifierProvider(create: (_) => EventTypeFilter()),
      ChangeNotifierProvider(
        create: (_) => EventGuestController(deps.eventGuestRepository),
      ),
      ChangeNotifierProvider(
        create: (_) => BringListController(deps.bringListRepository),
      ),
      ChangeNotifierProvider(
        create: (_) => EventPhotoController(
          deps.eventPhotoRepository,
          picker: deps.photoPicker,
          saver: deps.photoSaver,
        ),
      ),
      ChangeNotifierProvider(create: (_) => EventInvitationController()),
      // The Messages list belongs to the signed-in user too: it reloads and
      // re-subscribes to realtime on a new session.
      ChangeNotifierProxyProvider<AuthController, ChatListController>(
        create: (_) => ChatListController(deps.chatRepository),
        update: (_, auth, chats) => chats!..syncSession(auth.userId),
      ),
      // Same shape as the profile: the friend graph belongs to the signed-in
      // user, so it follows AuthController and reloads on a new session.
      ChangeNotifierProxyProvider<AuthController, FriendController>(
        create: (_) => FriendController(deps.friendRepository),
        update: (_, auth, friends) => friends!..syncSession(auth.userId),
      ),
      // Push notifications follow the session too. The device's token is
      // removed before a sign-out, while the session can still do it.
      ChangeNotifierProxyProvider<AuthController, PushController>(
        create: (context) {
          final push = PushController(
            deps.pushMessaging,
            deps.deviceTokenRepository,
            deps.pushPromptStore,
          );
          context.read<AuthController>().addSignOutHook(push.unregister);
          return push;
        },
        update: (_, auth, push) => push!..syncSession(auth.userId),
      ),
    ],
    child: child,
  );
}
