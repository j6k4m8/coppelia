import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/color_tokens.dart';
import '../../core/formatters.dart';
import '../../models/media_item.dart';
import '../../services/chromecast_service.dart';
import '../../services/log_service.dart';
import '../../state/app_state.dart';
import '../../state/layout_density.dart';
import '../../state/library_view.dart';
import '../../state/now_playing_layout.dart';
import 'app_snack.dart';
import 'artwork_fallback.dart';
import 'artwork_image.dart';
import 'corner_radius.dart';
import 'track_context_menu.dart';

/// Right-side panel for playback and queue control.
class NowPlayingPanel extends StatelessWidget {
  /// Creates the now playing panel.
  const NowPlayingPanel({
    super.key,
    this.layout = NowPlayingLayout.side,
  });

  /// Layout preference for the panel.
  final NowPlayingLayout layout;

  @override
  Widget build(BuildContext context) {
    return layout == NowPlayingLayout.side
        ? _SidePanel(layout: layout)
        : _BottomBar(layout: layout);
  }
}

double _actionIconSize(double scale, {bool compact = false}) =>
    compact ? (18 * scale).clamp(16.0, 20.0) : (20 * scale).clamp(18.0, 22.0);

({MediaItem? previous, MediaItem? next}) _adjacentTracks(
  List<MediaItem> queue,
  MediaItem? current,
) {
  if (current == null) {
    return (previous: null, next: null);
  }
  final index = queue.indexWhere((item) => item.id == current.id);
  if (index == -1) {
    return (previous: null, next: null);
  }
  return (
    previous: index > 0 ? queue[index - 1] : null,
    next: index + 1 < queue.length ? queue[index + 1] : null,
  );
}

Future<void> _showNowPlayingTrackMenu(
  BuildContext context,
  Offset position,
  MediaItem track, {
  bool closeOnNavigate = false,
}) async {
  final state = context.read<AppState>();
  await showTrackContextMenu(
    context: context,
    position: position,
    track: track,
    showPlayAction: false,
    onTap: () {},
    onPlayNext: () => state.playNext(track),
    onAddToQueue: () => state.enqueueTrack(track),
    onToggleFavorite: () => state.setTrackFavorite(
      track,
      !state.isFavoriteTrack(track.id),
    ),
    isFavorite: state.isFavoriteTrack(track.id),
    onGoToAlbum: track.albumId == null
        ? null
        : () {
            if (closeOnNavigate) {
              Navigator.of(context).maybePop();
            }
            state.selectAlbumById(track.albumId!);
          },
    onGoToArtist: track.artistIds.isEmpty
        ? null
        : () {
            if (closeOnNavigate) {
              Navigator.of(context).maybePop();
            }
            state.selectArtistById(track.artistIds.first);
          },
  );
}

Future<void> _showChromecastPicker(BuildContext context) async {
  final state = context.read<AppState>();
  final service = state.chromecast;
  if (service == null) return;
  final spinnerDelay = Future<void>.delayed(
    const Duration(seconds: 1),
  );
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      return SafeArea(
        child: StreamBuilder<List<ChromecastReceiver>>(
          stream: service.devicesStream,
          builder: (context, snapshot) {
            final devices = snapshot.data ?? const <ChromecastReceiver>[];
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ListTile(title: Text('Cast audio to')),
                FutureBuilder<void>(
                  future: spinnerDelay,
                  builder: (context, delaySnapshot) {
                    final showSpinner =
                        delaySnapshot.connectionState == ConnectionState.done;
                    if (devices.isEmpty) {
                      return SizedBox(
                        height: showSpinner ? 112 : 96,
                        child: showSpinner
                            ? const Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  SizedBox(height: 12),
                                  Text('Looking for Chromecast receivers…'),
                                ],
                              )
                            : null,
                      );
                    }
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: devices
                          .map((device) => ListTile(
                                leading: const Icon(Icons.cast),
                                title: Text(device.name),
                                subtitle: Text(device.model ?? 'Chromecast'),
                                onTap: () async {
                                  if (state.nowPlaying == null) {
                                    showAppSnack(context,
                                        'Start a track before casting audio.');
                                    return;
                                  }
                                  Navigator.of(context).pop();
                                  try {
                                    await state.connectAndCast(device);
                                  } catch (error, stackTrace) {
                                    unawaited(
                                      LogService.instance.then(
                                        (log) => log.error(
                                          'Chromecast cast failed',
                                          error,
                                          stackTrace,
                                        ),
                                      ),
                                    );
                                    if (context.mounted) {
                                      showAppSnack(
                                        context,
                                        _chromecastErrorMessage(error),
                                      );
                                    }
                                  }
                                },
                              ))
                          .toList(),
                    );
                  },
                ),
              ],
            );
          },
        ),
      );
    },
  );
}

Future<void> _toggleChromecast(BuildContext context) async {
  final state = context.read<AppState>();
  if (state.isCasting) {
    await state.disconnectCasting();
  } else {
    await _showChromecastPicker(context);
  }
}

String _chromecastErrorMessage(Object error) {
  final message = error.toString().toLowerCase();
  if (message.contains('loadmedia timed out') ||
      message.contains('load_failed') ||
      message.contains('load_cancelled')) {
    return 'Chromecast playback failed. Check that the receiver can access the Mac and media server.';
  }
  if (message.contains('not connected') ||
      message.contains('connect timed out')) {
    return 'Could not connect to the Chromecast receiver.';
  }
  return 'Unable to cast audio. Check the Chromecast and network connection.';
}

class _SidePanel extends StatefulWidget {
  const _SidePanel({required this.layout});

  final NowPlayingLayout layout;
  static const double _width = 256;

  @override
  State<_SidePanel> createState() => _SidePanelState();
}

class _SidePanelState extends State<_SidePanel> {
  bool _showQueue = false;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final densityScale = state.layoutDensity.scaleDouble;
    double space(double value) => value * densityScale;
    final actionIconSize = _actionIconSize(densityScale, compact: true);
    final isTouch = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.fuchsia);
    final track = state.nowPlaying;
    final isFavorite = track == null ? false : state.isFavoriteTrack(track.id);
    final isUpdating =
        track == null ? false : state.isFavoriteTrackUpdating(track.id);
    final neighbors = _adjacentTracks(state.queue, track);
    return Container(
      width: _SidePanel._width,
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 18).scale(densityScale),
      decoration: BoxDecoration(
        color: ColorTokens.panelBackground(context),
        border: Border(
          left: BorderSide(color: ColorTokens.border(context)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SwipeTrackSwitcher(
            current: track,
            previous: neighbors.previous,
            next: neighbors.next,
            onNext: state.nextTrack,
            onPrevious: state.previousTrack,
            enabled: isTouch && track != null && state.nowPlayingSwipeEnabled,
            onTap:
                track == null ? null : () => _openExpandedNowPlaying(context),
            onContextMenu: track == null
                ? null
                : (position) =>
                    _showNowPlayingTrackMenu(context, position, track),
            builder: (item) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Artwork(track: item),
                  SizedBox(height: space(12).clamp(8.0, 16.0)),
                  Text(
                    item?.title ?? 'Nothing queued',
                    style: Theme.of(context).textTheme.titleLarge,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: space(3).clamp(2.0, 6.0)),
                  _NowPlayingMeta(track: item),
                ],
              );
            },
          ),
          SizedBox(height: space(10).clamp(6.0, 14.0)),
          AnimatedBuilder(
            animation: Listenable.merge([
              state.positionListenable,
              state.durationListenable,
            ]),
            builder: (context, _) {
              return _ProgressScrubber(
                position: state.position,
                duration: state.duration,
                onSeek: state.seek,
                compact: true,
              );
            },
          ),
          SizedBox(height: space(6).clamp(4.0, 10.0)),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (track != null)
                _FavoriteButton(
                  track: track,
                  isFavorite: isFavorite,
                  isUpdating: isUpdating,
                  iconSize: actionIconSize,
                )
              else
                const SizedBox(width: 24),
              _Controls(
                isPlaying: state.isPlaying,
                isPreparingPlayback: state.isPreparingPlayback,
                onPlayPause: state.togglePlayback,
                onNext: state.nextTrack,
                onPrevious: state.previousTrack,
                compact: true,
              ),
              if (state.chromecast != null)
                IconButton(
                  iconSize: actionIconSize,
                  icon: Icon(
                    state.isCasting ? Icons.cast_connected : Icons.cast,
                  ),
                  tooltip:
                      state.isCasting ? 'Disconnect Chromecast' : 'Cast audio',
                  onPressed: () => _toggleChromecast(context),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 36,
                    height: 36,
                  ),
                ),
              IconButton(
                iconSize: actionIconSize,
                tooltip: _showQueue ? 'Hide queue' : 'Show queue',
                icon: const Icon(Icons.queue_music),
                onPressed: () {
                  setState(() {
                    _showQueue = !_showQueue;
                  });
                },
                style: _showQueue
                    ? IconButton.styleFrom(
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.12),
                        foregroundColor: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
              ),
            ],
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: _showQueue
                  ? _SidePanelQueue(
                      key: const ValueKey('side-panel-queue'),
                      queue: state.queue,
                      nowPlaying: track,
                      onPlayQueueIndex: state.playQueueIndex,
                    )
                  : const SizedBox.shrink(
                      key: ValueKey('side-panel-queue-collapsed'),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.layout});

  final NowPlayingLayout layout;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final densityScale = state.layoutDensity.scaleDouble;
    double space(double value) => value * densityScale;
    final bottomSafePadding = MediaQuery.of(context).viewPadding.bottom;
    final actionIconSize = _actionIconSize(densityScale);
    final isTouch = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.fuchsia);
    final track = state.nowPlaying;
    final isFavorite = track == null ? false : state.isFavoriteTrack(track.id);
    final isUpdating =
        track == null ? false : state.isFavoriteTrackUpdating(track.id);
    final neighbors = _adjacentTracks(state.queue, track);
    final panel = Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 16)
          .scale(densityScale)
          .add(EdgeInsets.only(bottom: bottomSafePadding)),
      decoration: BoxDecoration(
        color: ColorTokens.panelBackground(context),
        border: Border(
          top: BorderSide(color: ColorTokens.border(context)),
        ),
      ),
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 680;
            Widget buildTitleBlock(MediaItem? item) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item?.title ?? 'Nothing queued',
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: space(4).clamp(2.0, 6.0)),
                  _NowPlayingMeta(track: item),
                ],
              );
            }

            Widget buildMiniRow(MediaItem? item) {
              return Row(
                children: [
                  _MiniArtwork(track: item),
                  SizedBox(width: space(12).clamp(8.0, 16.0)),
                  Expanded(child: buildTitleBlock(item)),
                ],
              );
            }

            if (isNarrow) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SwipeTrackSwitcher(
                    current: track,
                    previous: neighbors.previous,
                    next: neighbors.next,
                    onNext: state.nextTrack,
                    onPrevious: state.previousTrack,
                    enabled: isTouch &&
                        track != null &&
                        state.nowPlayingSwipeEnabled,
                    onTap: track == null
                        ? null
                        : () => _openExpandedNowPlaying(context),
                    onContextMenu: track == null
                        ? null
                        : (position) =>
                            _showNowPlayingTrackMenu(context, position, track),
                    builder: buildMiniRow,
                  ),
                  SizedBox(height: space(10).clamp(6.0, 14.0)),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (track != null)
                        _FavoriteButton(
                          track: track,
                          isFavorite: isFavorite,
                          isUpdating: isUpdating,
                          iconSize: actionIconSize,
                        ),
                      if (track != null)
                        _RepeatButton(
                          mode: state.repeatMode,
                          onTap: state.toggleRepeatMode,
                        ),
                      IconButton(
                        iconSize: actionIconSize,
                        icon: const Icon(Icons.queue_music),
                        onPressed: () =>
                            state.selectLibraryView(LibraryView.queue),
                      ),
                      if (state.chromecast != null)
                        IconButton(
                          iconSize: actionIconSize,
                          icon: Icon(
                            state.isCasting ? Icons.cast_connected : Icons.cast,
                          ),
                          tooltip: state.isCasting
                              ? 'Disconnect Chromecast'
                              : 'Cast audio',
                          onPressed: () => _toggleChromecast(context),
                        ),
                      _Controls(
                        isPlaying: state.isPlaying,
                        isPreparingPlayback: state.isPreparingPlayback,
                        onPlayPause: state.togglePlayback,
                        onNext: state.nextTrack,
                        onPrevious: state.previousTrack,
                      ),
                    ],
                  ),
                  SizedBox(height: space(6).clamp(4.0, 10.0)),
                  RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([
                        state.positionListenable,
                        state.durationListenable,
                      ]),
                      builder: (context, _) {
                        return _ProgressScrubber(
                          position: state.position,
                          duration: state.duration,
                          onSeek: state.seek,
                          compact: true,
                          inlineTimes: true,
                        );
                      },
                    ),
                  ),
                ],
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _SwipeTrackSwitcher(
                        current: track,
                        previous: neighbors.previous,
                        next: neighbors.next,
                        onNext: state.nextTrack,
                        onPrevious: state.previousTrack,
                        enabled: isTouch &&
                            track != null &&
                            state.nowPlayingSwipeEnabled,
                        onTap: track == null
                            ? null
                            : () => _openExpandedNowPlaying(context),
                        onContextMenu: track == null
                            ? null
                            : (position) => _showNowPlayingTrackMenu(
                                  context,
                                  position,
                                  track,
                                ),
                        builder: (item) {
                          return Row(
                            children: [
                              _MiniArtwork(track: item),
                              SizedBox(
                                width: space(16).clamp(10.0, 20.0),
                              ),
                              Expanded(child: buildTitleBlock(item)),
                            ],
                          );
                        },
                      ),
                    ),
                    if (track != null)
                      _FavoriteButton(
                        track: track,
                        isFavorite: isFavorite,
                        isUpdating: isUpdating,
                        iconSize: actionIconSize,
                      ),
                    if (track != null)
                      _RepeatButton(
                        mode: state.repeatMode,
                        onTap: state.toggleRepeatMode,
                      ),
                    IconButton(
                      iconSize: actionIconSize,
                      icon: const Icon(Icons.queue_music),
                      onPressed: () =>
                          state.selectLibraryView(LibraryView.queue),
                    ),
                    if (state.chromecast != null)
                      IconButton(
                        iconSize: actionIconSize,
                        icon: Icon(
                          state.isCasting ? Icons.cast_connected : Icons.cast,
                        ),
                        tooltip: state.isCasting
                            ? 'Disconnect Chromecast'
                            : 'Cast audio',
                        onPressed: () => _toggleChromecast(context),
                      ),
                    _Controls(
                      isPlaying: state.isPlaying,
                      isPreparingPlayback: state.isPreparingPlayback,
                      onPlayPause: state.togglePlayback,
                      onNext: state.nextTrack,
                      onPrevious: state.previousTrack,
                    ),
                  ],
                ),
                SizedBox(height: space(6).clamp(4.0, 10.0)),
                RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([
                      state.positionListenable,
                      state.durationListenable,
                    ]),
                    builder: (context, _) {
                      return _ProgressScrubber(
                        position: state.position,
                        duration: state.duration,
                        onSeek: state.seek,
                        compact: true,
                        inlineTimes: true,
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (!isTouch || track == null || !state.nowPlayingExpandGestureEnabled) {
      return panel;
    }
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity < -300) {
          _openExpandedNowPlaying(context);
        }
      },
      child: panel,
    );
  }
}

class _SidePanelQueue extends StatelessWidget {
  const _SidePanelQueue({
    super.key,
    required this.queue,
    required this.nowPlaying,
    required this.onPlayQueueIndex,
  });

  final List<MediaItem> queue;
  final MediaItem? nowPlaying;
  final Future<void> Function(int index) onPlayQueueIndex;

  @override
  Widget build(BuildContext context) {
    final densityScale = context.watch<AppState>().layoutDensity.scaleDouble;
    double space(double value) => value * densityScale;
    double clamped(double value, {double min = 0, double max = 999}) =>
        (value * densityScale).clamp(min, max);
    final currentIndex = nowPlaying == null
        ? -1
        : queue.indexWhere((item) => item.id == nowPlaying!.id);
    final firstNextIndex = currentIndex < 0 ? 0 : currentIndex + 1;
    final upcoming = <({int index, MediaItem track})>[
      for (var index = firstNextIndex; index < queue.length; index++)
        (index: index, track: queue[index]),
    ];

    return Padding(
      padding: EdgeInsets.only(top: space(12).clamp(8.0, 16.0)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(color: ColorTokens.border(context, 0.12), height: 1),
          SizedBox(height: space(10).clamp(6.0, 14.0)),
          Row(
            children: [
              Text(
                'Next playing',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: ColorTokens.textSecondary(context, 0.8),
                    ),
              ),
              const Spacer(),
              Text(
                '${upcoming.length}',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: ColorTokens.textSecondary(context, 0.62),
                    ),
              ),
            ],
          ),
          SizedBox(height: space(8).clamp(6.0, 12.0)),
          Expanded(
            child: upcoming.isEmpty
                ? Text(
                    'End of queue.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: ColorTokens.textSecondary(context, 0.7),
                        ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: upcoming.length,
                    separatorBuilder: (context, index) =>
                        SizedBox(height: space(6).clamp(4.0, 10.0)),
                    itemBuilder: (context, index) {
                      final item = upcoming[index];
                      return _SidePanelQueueItem(
                        track: item.track,
                        queueIndex: item.index,
                        artworkSize: clamped(34, min: 28, max: 40),
                        onTap: () => onPlayQueueIndex(item.index),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _SidePanelQueueItem extends StatelessWidget {
  const _SidePanelQueueItem({
    required this.track,
    required this.queueIndex,
    required this.artworkSize,
    required this.onTap,
  });

  final MediaItem track;
  final int queueIndex;
  final double artworkSize;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final densityScale = context.watch<AppState>().layoutDensity.scaleDouble;
    double space(double value) => value * densityScale;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(context.scaledRadius(12)),
        onTap: onTap,
        onSecondaryTapDown: (details) =>
            _showNowPlayingTrackMenu(context, details.globalPosition, track),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: space(4).clamp(2.0, 6.0),
            vertical: space(4).clamp(3.0, 6.0),
          ),
          child: Row(
            children: [
              Text(
                '${queueIndex + 1}',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: ColorTokens.textSecondary(context, 0.55),
                    ),
              ),
              SizedBox(width: space(8).clamp(6.0, 10.0)),
              _NowPlayingArtworkImage(
                imageUrl: track.imageUrl,
                size: artworkSize,
                borderRadius: context.scaledRadius(8),
                iconSize: (16 * densityScale).clamp(12.0, 18.0),
              ),
              SizedBox(width: space(8).clamp(6.0, 10.0)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: ColorTokens.textPrimary(context),
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    SizedBox(height: space(2).clamp(1.0, 4.0)),
                    Text(
                      track.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: ColorTokens.textSecondary(context, 0.68),
                          ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: space(6).clamp(4.0, 8.0)),
              Text(
                formatDuration(track.duration),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: ColorTokens.textSecondary(context, 0.55),
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NowPlayingMeta extends StatelessWidget {
  const _NowPlayingMeta({required this.track});

  final MediaItem? track;

  @override
  Widget build(BuildContext context) {
    if (track == null) {
      return Text(
        'Pick a track to start listening.',
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: ColorTokens.textSecondary(context)),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }
    final densityScale = context.watch<AppState>().layoutDensity.scaleDouble;
    double space(double value) => value * densityScale;
    final state = context.read<AppState>();
    final baseStyle = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: ColorTokens.textSecondary(context));
    final linkStyle = baseStyle?.copyWith(
      color: Theme.of(context).colorScheme.primary,
    );
    final artistLabel = track!.artists.isNotEmpty
        ? track!.artists.join(', ')
        : 'Unknown Artist';
    return Row(
      children: [
        Flexible(
          child: MouseRegion(
            cursor: track!.artistIds.isEmpty
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: track!.artistIds.isEmpty
                  ? null
                  : () => state.selectArtistById(track!.artistIds.first),
              child: Text(
                artistLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: track!.artistIds.isEmpty ? baseStyle : linkStyle,
              ),
            ),
          ),
        ),
        SizedBox(width: space(6).clamp(4.0, 10.0)),
        Text(
          '•',
          style: TextStyle(
            color: ColorTokens.textSecondary(context, 0.4),
          ),
        ),
        SizedBox(width: space(6).clamp(4.0, 10.0)),
        Flexible(
          child: MouseRegion(
            cursor: track!.albumId == null
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: track!.albumId == null
                  ? null
                  : () => state.selectAlbumById(track!.albumId!),
              child: Text(
                track!.album,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: track!.albumId == null ? baseStyle : linkStyle,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({
    required this.track,
    required this.isFavorite,
    required this.isUpdating,
    required this.iconSize,
  });

  final MediaItem track;
  final bool isFavorite;
  final bool isUpdating;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final theme = Theme.of(context);
    final densityScale = context.watch<AppState>().layoutDensity.scaleDouble;
    double clamped(double value, {double min = 0, double max = 999}) =>
        (value * densityScale).clamp(min, max);
    if (isUpdating) {
      return SizedBox(
        width: clamped(18, min: 14, max: 22),
        height: clamped(18, min: 14, max: 22),
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: theme.colorScheme.primary,
        ),
      );
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => runWithSnack(
          context,
          () => state.setTrackFavorite(track, !isFavorite),
        ),
        child: SizedBox(
          width: clamped(24, min: 18, max: 30),
          height: clamped(24, min: 18, max: 30),
          child: Center(
            child: Icon(
              isFavorite ? Icons.favorite : Icons.favorite_border,
              size: iconSize,
              color: isFavorite
                  ? theme.colorScheme.primary
                  : ColorTokens.textSecondary(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProgressScrubber extends StatelessWidget {
  const _ProgressScrubber({
    required this.position,
    required this.duration,
    required this.onSeek,
    this.compact = false,
    this.inlineTimes = false,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;
  final bool compact;
  final bool inlineTimes;

  @override
  Widget build(BuildContext context) {
    final totalMs = duration.inMilliseconds;
    final currentMs = position.inMilliseconds.clamp(0, totalMs);
    final value = totalMs > 0 ? currentMs / totalMs : 0.0;
    final densityScale = context.watch<AppState>().layoutDensity.scaleDouble;
    final height = ((compact ? 32.0 : 40.0) * densityScale).clamp(24.0, 52.0);
    final trackHeight = ((compact ? 4.0 : 6.0) * densityScale).clamp(2.0, 8.0);
    final thumbRadius = ((compact ? 6.0 : 8.0) * densityScale).clamp(4.0, 10.0);
    final overlayRadius =
        ((compact ? 10.0 : 12.0) * densityScale).clamp(6.0, 14.0);
    final primary = Theme.of(context).colorScheme.primary;

    final textStyle = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: ColorTokens.textSecondary(context));
    final slider = SizedBox(
      height: height,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: trackHeight,
          activeTrackColor: primary,
          inactiveTrackColor: primary.withValues(alpha: 0.2),
          thumbColor: primary,
          overlayColor: primary.withValues(alpha: 0.15),
          thumbShape: RoundSliderThumbShape(enabledThumbRadius: thumbRadius),
          overlayShape: RoundSliderOverlayShape(overlayRadius: overlayRadius),
        ),
        child: Slider(
          value: value,
          onChanged: totalMs <= 0
              ? null
              : (newValue) {
                  final targetMs = (totalMs * newValue).round();
                  onSeek(Duration(milliseconds: targetMs));
                },
        ),
      ),
    );
    if (inlineTimes) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(formatDuration(position), style: textStyle),
          SizedBox(width: (8 * densityScale).clamp(4.0, 12.0)),
          Expanded(child: slider),
          SizedBox(width: (8 * densityScale).clamp(4.0, 12.0)),
          Text(formatDuration(duration), style: textStyle),
        ],
      );
    }
    return Column(
      children: [
        slider,
        SizedBox(
          height: (6 * densityScale).clamp(4.0, 10.0),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              formatDuration(position),
              style: textStyle,
            ),
            Text(
              formatDuration(duration),
              style: textStyle,
            ),
          ],
        ),
      ],
    );
  }
}

class _SwipeTrackSwitcher extends StatefulWidget {
  const _SwipeTrackSwitcher({
    required this.current,
    required this.previous,
    required this.next,
    required this.onNext,
    required this.onPrevious,
    required this.builder,
    this.onTap,
    this.onContextMenu,
    this.enabled = true,
  });

  final MediaItem? current;
  final MediaItem? previous;
  final MediaItem? next;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final Widget Function(MediaItem? track) builder;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onContextMenu;
  final bool enabled;

  @override
  State<_SwipeTrackSwitcher> createState() => _SwipeTrackSwitcherState();
}

class _SwipeTrackSwitcherState extends State<_SwipeTrackSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _dragRange = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(vsync: this);
  }

  @override
  void didUpdateWidget(covariant _SwipeTrackSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.current?.id != widget.current?.id) {
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _clampDrag(double value,
      {required bool hasPrevious, required bool hasNext}) {
    final minDrag = hasNext ? -_dragRange : 0.0;
    final maxDrag = hasPrevious ? _dragRange : 0.0;
    return value.clamp(minDrag, maxDrag);
  }

  Future<void> _settleDrag({
    required double target,
    required VoidCallback action,
  }) async {
    await _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
    action();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final hasPrevious = widget.previous != null;
        final hasNext = widget.next != null;
        _dragRange =
            (constraints.maxWidth * 1.0).clamp(220.0, 520.0).toDouble();
        final canDrag = widget.enabled && (hasPrevious || hasNext);
        final baseContent = ClipRect(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final offset = _clampDrag(
                _controller.value,
                hasPrevious: hasPrevious,
                hasNext: hasNext,
              );
              final progress = _dragRange == 0
                  ? 0.0
                  : (offset / _dragRange).clamp(-1.0, 1.0);
              final absProgress = progress.abs();
              final scaledProgress =
                  (absProgress + 0.3 * absProgress * absProgress)
                      .clamp(0.0, 1.0);
              final scaledOffset = _dragRange == 0
                  ? 0.0
                  : _dragRange * scaledProgress * progress.sign;
              final currentOpacity = (1 - 0.35 * absProgress).clamp(0.55, 1.0);
              const peekStart = 0.2;
              final previousOpacity = progress > peekStart
                  ? ((progress - peekStart) / (1 - peekStart)).clamp(0.0, 1.0)
                  : 0.0;
              final nextOpacity = progress < -peekStart
                  ? ((-progress - peekStart) / (1 - peekStart)).clamp(0.0, 1.0)
                  : 0.0;
              Widget buildSlot(MediaItem? item) {
                return SizedBox(
                  width: constraints.maxWidth,
                  child: widget.builder(item),
                );
              }

              return Stack(
                alignment: Alignment.center,
                children: [
                  if (hasPrevious)
                    IgnorePointer(
                      child: Opacity(
                        opacity: previousOpacity,
                        child: Transform.translate(
                          offset: Offset(scaledOffset - _dragRange, 0),
                          child: buildSlot(widget.previous),
                        ),
                      ),
                    ),
                  if (hasNext)
                    IgnorePointer(
                      child: Opacity(
                        opacity: nextOpacity,
                        child: Transform.translate(
                          offset: Offset(scaledOffset + _dragRange, 0),
                          child: buildSlot(widget.next),
                        ),
                      ),
                    ),
                  Opacity(
                    opacity: currentOpacity,
                    child: Transform.translate(
                      offset: Offset(scaledOffset, 0),
                      child: buildSlot(widget.current),
                    ),
                  ),
                ],
              );
            },
          ),
        );
        final interactiveChild = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onLongPressStart: widget.onContextMenu == null
              ? null
              : (details) => widget.onContextMenu!.call(details.globalPosition),
          onSecondaryTapDown: widget.onContextMenu == null
              ? null
              : (details) => widget.onContextMenu!.call(details.globalPosition),
          onHorizontalDragStart: canDrag
              ? (_) {
                  _controller.stop();
                }
              : null,
          onHorizontalDragUpdate: canDrag
              ? (details) {
                  _controller.value = _clampDrag(
                    _controller.value + details.delta.dx,
                    hasPrevious: hasPrevious,
                    hasNext: hasNext,
                  );
                }
              : null,
          onHorizontalDragEnd: canDrag
              ? (details) {
                  if (_dragRange == 0) {
                    return;
                  }
                  final velocity = details.primaryVelocity ?? 0;
                  final progress =
                      (_controller.value / _dragRange).clamp(-1.0, 1.0);
                  if (hasNext && (progress < -0.45 || velocity < -800)) {
                    _settleDrag(target: -_dragRange, action: widget.onNext);
                    return;
                  }
                  if (hasPrevious && (progress > 0.45 || velocity > 800)) {
                    _settleDrag(target: _dragRange, action: widget.onPrevious);
                    return;
                  }
                  _controller.animateTo(
                    0.0,
                    duration: const Duration(milliseconds: 140),
                    curve: Curves.easeOutCubic,
                  );
                }
              : null,
          child: baseContent,
        );
        if (widget.onTap == null) {
          return interactiveChild;
        }
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          child: interactiveChild,
        );
      },
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({this.track});

  final MediaItem? track;

  @override
  Widget build(BuildContext context) {
    final densityScale = context.watch<AppState>().layoutDensity.scaleDouble;
    double clamped(double value, {double min = 0, double max = 999}) =>
        (value * densityScale).clamp(min, max);
    final imageUrl = track?.imageUrl;
    return _NowPlayingArtworkImage(
      imageUrl: imageUrl,
      borderRadius: context.scaledRadius(clamped(24, min: 14, max: 30)),
      iconSize: clamped(48, min: 34, max: 60),
      useAspectRatio: true,
    );
  }
}

class _MiniArtwork extends StatelessWidget {
  const _MiniArtwork({this.track});

  final MediaItem? track;

  @override
  Widget build(BuildContext context) {
    final densityScale = context.watch<AppState>().layoutDensity.scaleDouble;
    double clamped(double value, {double min = 0, double max = 999}) =>
        (value * densityScale).clamp(min, max);
    final imageUrl = track?.imageUrl;
    final artSize = clamped(56, min: 40, max: 68);
    return _NowPlayingArtworkImage(
      imageUrl: imageUrl,
      size: artSize,
      borderRadius: context.scaledRadius(clamped(14, min: 10, max: 18)),
      iconSize: clamped(24, min: 16, max: 28),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.isPlaying,
    required this.isPreparingPlayback,
    required this.onPlayPause,
    required this.onNext,
    required this.onPrevious,
    this.compact = false,
  });

  final bool isPlaying;
  final bool isPreparingPlayback;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final densityScale = context.watch<AppState>().layoutDensity.scaleDouble;
    double clamped(double value, {double min = 0, double max = 999}) =>
        (value * densityScale).clamp(min, max);
    // Material's skip glyphs fill less of their box than the other actions.
    final iconSize = _actionIconSize(densityScale, compact: compact) * 1.4;
    final iconButtonSize =
        compact ? clamped(36, min: 32, max: 40) : clamped(48, min: 40, max: 56);
    final playButtonSize =
        compact ? clamped(44, min: 38, max: 50) : clamped(52, min: 42, max: 62);
    final playPadding =
        compact ? clamped(10, min: 8, max: 14) : clamped(14, min: 10, max: 18);
    final playIconSize =
        compact ? clamped(20, min: 16, max: 24) : clamped(22, min: 16, max: 26);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        IconButton(
          iconSize: iconSize,
          icon: const Icon(Icons.skip_previous),
          onPressed: onPrevious,
          visualDensity: compact ? VisualDensity.compact : null,
          padding: compact ? EdgeInsets.zero : null,
          constraints: compact
              ? BoxConstraints.tightFor(
                  width: iconButtonSize,
                  height: iconButtonSize,
                )
              : null,
        ),
        SizedBox(
          width: playButtonSize,
          height: playButtonSize,
          child: Stack(
            alignment: Alignment.center,
            children: [
              FilledButton(
                onPressed: onPlayPause,
                style: FilledButton.styleFrom(
                  shape: const CircleBorder(),
                  padding: EdgeInsets.all(
                    playPadding,
                  ),
                ),
                child: Icon(
                  isPlaying ? Icons.pause : Icons.play_arrow,
                  size: playIconSize,
                ),
              ),
              if (isPreparingPlayback)
                IgnorePointer(
                  child: SizedBox(
                    width: playButtonSize,
                    height: playButtonSize,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        IconButton(
          iconSize: iconSize,
          icon: const Icon(Icons.skip_next),
          onPressed: onNext,
          visualDensity: compact ? VisualDensity.compact : null,
          padding: compact ? EdgeInsets.zero : null,
          constraints: compact
              ? BoxConstraints.tightFor(
                  width: iconButtonSize,
                  height: iconButtonSize,
                )
              : null,
        ),
      ],
    );
  }
}

class _RepeatButton extends StatelessWidget {
  const _RepeatButton({
    required this.mode,
    required this.onTap,
  });

  final LoopMode mode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final densityScale = context.watch<AppState>().layoutDensity.scaleDouble;
    final isActive = mode != LoopMode.off;
    final icon = mode == LoopMode.one ? Icons.repeat_one : Icons.repeat;
    final color = isActive
        ? Theme.of(context).colorScheme.primary
        : ColorTokens.textSecondary(context, 0.6);
    return IconButton(
      icon: Icon(icon, color: color),
      iconSize: _actionIconSize(densityScale),
      onPressed: onTap,
      tooltip: mode == LoopMode.one
          ? 'Repeat one'
          : mode == LoopMode.all
              ? 'Repeat all'
              : 'Repeat off',
    );
  }
}

void _openExpandedNowPlaying(BuildContext context) {
  showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (context, _, __) => const _NowPlayingExpandedView(),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.16),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      );
    },
  );
}

class _NowPlayingExpandedView extends StatelessWidget {
  const _NowPlayingExpandedView();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final track = state.nowPlaying;
    final densityScale = state.layoutDensity.scaleDouble;
    double space(double value) => value * densityScale;
    final isTouch = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.fuchsia);
    final padding = EdgeInsets.all(space(24).clamp(16.0, 32.0));
    final actionIconSize = _actionIconSize(densityScale);
    final theme = Theme.of(context);
    final isFavorite = track == null ? false : state.isFavoriteTrack(track.id);
    final isUpdating =
        track == null ? false : state.isFavoriteTrackUpdating(track.id);
    final neighbors = _adjacentTracks(state.queue, track);
    final topBar = Row(
      children: [
        const Spacer(),
        IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    );

    Widget content = SafeArea(
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: ColorTokens.backgroundGradient(context),
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Column(
          children: [
            topBar,
            SizedBox(height: space(18)),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final maxArt = math.min(
                    constraints.maxHeight * 0.72,
                    constraints.maxWidth * 0.86,
                  );
                  final artworkSize = maxArt.clamp(240.0, 620.0).toDouble();
                  return _SwipeTrackSwitcher(
                    current: track,
                    previous: neighbors.previous,
                    next: neighbors.next,
                    onNext: state.nextTrack,
                    onPrevious: state.previousTrack,
                    enabled: isTouch &&
                        track != null &&
                        state.nowPlayingSwipeEnabled,
                    onContextMenu: track == null
                        ? null
                        : (position) => _showNowPlayingTrackMenu(
                              context,
                              position,
                              track,
                              closeOnNavigate: true,
                            ),
                    builder: (item) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Center(
                              child: _ExpandedArtwork(
                                track: item,
                                size: artworkSize,
                              ),
                            ),
                          ),
                          SizedBox(height: space(12)),
                          Text(
                            item?.title ?? 'Nothing queued',
                            style: theme.textTheme.headlineMedium,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          SizedBox(height: space(8)),
                          _NowPlayingMeta(track: item),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
            SizedBox(height: space(20)),
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: Listenable.merge([
                  state.positionListenable,
                  state.durationListenable,
                ]),
                builder: (context, _) {
                  return _ProgressScrubber(
                    position: state.position,
                    duration: state.duration,
                    onSeek: state.seek,
                  );
                },
              ),
            ),
            SizedBox(height: space(18)),
            RepaintBoundary(
              child: Row(
                children: [
                  if (track != null)
                    _FavoriteButton(
                      track: track,
                      isFavorite: isFavorite,
                      isUpdating: isUpdating,
                      iconSize: actionIconSize,
                    ),
                  if (track != null)
                    _RepeatButton(
                      mode: state.repeatMode,
                      onTap: state.toggleRepeatMode,
                    ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.center,
                      child: _Controls(
                        isPlaying: state.isPlaying,
                        isPreparingPlayback: state.isPreparingPlayback,
                        onPlayPause: state.togglePlayback,
                        onNext: state.nextTrack,
                        onPrevious: state.previousTrack,
                      ),
                    ),
                  ),
                  if (state.chromecast != null)
                    IconButton(
                      iconSize: actionIconSize,
                      icon: Icon(
                        state.isCasting ? Icons.cast_connected : Icons.cast,
                      ),
                      tooltip: state.isCasting
                          ? 'Disconnect Chromecast'
                          : 'Cast audio',
                      onPressed: () => _toggleChromecast(context),
                    ),
                  IconButton(
                    iconSize: actionIconSize,
                    icon: const Icon(Icons.queue_music),
                    onPressed: () {
                      Navigator.of(context).maybePop();
                      state.selectLibraryView(LibraryView.queue);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (isTouch) {
      content = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragEnd: (details) {
          final velocity = details.primaryVelocity ?? 0;
          if (velocity > 300) {
            Navigator.of(context).maybePop();
          }
        },
        child: content,
      );
    }
    return Material(
      color: Colors.transparent,
      child: content,
    );
  }
}

class _ExpandedArtwork extends StatelessWidget {
  const _ExpandedArtwork({required this.track, required this.size});

  final MediaItem? track;
  final double size;

  @override
  Widget build(BuildContext context) {
    final densityScale = context.watch<AppState>().layoutDensity.scaleDouble;
    double clamped(double value, {double min = 0, double max = 999}) =>
        (value * densityScale).clamp(min, max);
    final imageUrl = track?.imageUrl;
    final radius = context.scaledRadius(clamped(28, min: 18, max: 34));
    return _NowPlayingArtworkImage(
      imageUrl: imageUrl,
      size: size,
      borderRadius: radius,
      iconSize: clamped(60, min: 40, max: 84),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: ColorTokens.border(context, 0.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 30,
            offset: const Offset(0, 18),
          ),
        ],
      ),
    );
  }
}

class _NowPlayingArtworkImage extends StatelessWidget {
  const _NowPlayingArtworkImage({
    required this.imageUrl,
    required this.borderRadius,
    required this.iconSize,
    this.size,
    this.decoration,
    this.useAspectRatio = false,
  });

  final String? imageUrl;
  final double borderRadius;
  final double iconSize;
  final double? size;
  final BoxDecoration? decoration;
  final bool useAspectRatio;

  @override
  Widget build(BuildContext context) {
    assert(
      decoration == null || size != null,
      'Decoration requires a fixed size.',
    );
    final fallback = ArtworkFallback(
      width: size,
      height: size,
      icon: Icons.music_note,
      iconSize: iconSize,
    );
    final image = ArtworkImage(
      imageUrl: imageUrl,
      fit: BoxFit.cover,
      placeholder: fallback,
    );
    Widget child = image;
    if (useAspectRatio) {
      child = AspectRatio(aspectRatio: 1, child: image);
    } else if (size != null) {
      child = SizedBox(width: size, height: size, child: image);
    }
    final clipped = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: child,
    );
    if (decoration == null) {
      return clipped;
    }
    return Container(
      width: size,
      height: size,
      decoration: decoration,
      child: clipped,
    );
  }
}
