/// Task 8.3: Property test for priority-based source selection with remote origins
///
/// **Feature: library-sharing, Property 9: Priority-based source selection with remote origins**
/// **Validates: Requirements 4.6**
library;

import 'dart:math';

import 'package:beadline/models/source.dart';
import 'package:beadline/models/source_collection.dart';
import 'package:beadline/models/source_origin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

/// Generator helpers for priority-based source selection property tests.
class _PrioritySelectionGenerators {
  static final Random _random = Random();
  static const Uuid _uuid = Uuid();

  static const _chars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

  /// Generate a random string of length [minLength]–[maxLength].
  static String _randomString({int minLength = 1, int maxLength = 20}) {
    final length = minLength + _random.nextInt(maxLength - minLength + 1);
    return String.fromCharCodes(
      Iterable.generate(
        length,
        (_) => _chars.codeUnitAt(_random.nextInt(_chars.length)),
      ),
    );
  }

  /// Generate a random [LocalFileOrigin].
  static LocalFileOrigin randomLocalFileOrigin() {
    return LocalFileOrigin('/path/to/${_randomString(minLength: 3, maxLength: 15)}.mp3');
  }

  /// Generate a random [UrlOrigin].
  static UrlOrigin randomUrlOrigin() {
    final host = _randomString(minLength: 3, maxLength: 10);
    final file = _randomString(minLength: 3, maxLength: 10);
    return UrlOrigin('https://$host.example.com/$file.mp4');
  }

  /// Generate a random [RemoteSourceOrigin].
  static RemoteSourceOrigin randomRemoteSourceOrigin() {
    final host = _randomString(minLength: 3, maxLength: 10);
    final port = 1024 + _random.nextInt(64511);
    final token = _uuid.v4();
    final serverHost = _randomString(minLength: 3, maxLength: 10);
    final serverPort = 1 + _random.nextInt(65535);
    return RemoteSourceOrigin(
      'http://$host:$port/source/$token',
      'beadline://$serverHost:$serverPort',
      _uuid.v4(),
    );
  }

  /// Generate a random [SourceOrigin] of any type (local, url, or remote).
  static SourceOrigin randomOrigin() {
    final roll = _random.nextInt(3);
    switch (roll) {
      case 0:
        return randomLocalFileOrigin();
      case 1:
        return randomUrlOrigin();
      default:
        return randomRemoteSourceOrigin();
    }
  }

  /// Generate a list of distinct priority values of the given [count].
  /// Returns shuffled priorities in range 0–99.
  static List<int> distinctPriorities(int count) {
    assert(count <= 100);
    final all = List.generate(100, (i) => i);
    all.shuffle(_random);
    return all.sublist(0, count);
  }

  /// Create a [DisplaySource] with the given origin and priority.
  static DisplaySource createDisplaySource({
    required SourceOrigin origin,
    required int priority,
  }) {
    return DisplaySource(
      id: _uuid.v4(),
      origin: origin,
      priority: priority,
      displayType: _random.nextBool() ? DisplayType.video : DisplayType.image,
    );
  }

  /// Create an [AudioSource] with the given origin and priority.
  static AudioSource createAudioSource({
    required SourceOrigin origin,
    required int priority,
  }) {
    return AudioSource(
      id: _uuid.v4(),
      origin: origin,
      priority: priority,
      format: AudioFormat.values[_random.nextInt(AudioFormat.values.length)],
    );
  }

  /// Create an [AccompanimentSource] with the given origin and priority.
  static AccompanimentSource createAccompanimentSource({
    required SourceOrigin origin,
    required int priority,
  }) {
    return AccompanimentSource(
      id: _uuid.v4(),
      origin: origin,
      priority: priority,
      format: AudioFormat.values[_random.nextInt(AudioFormat.values.length)],
    );
  }

  /// Create a [HoverSource] with the given origin and priority.
  static HoverSource createHoverSource({
    required SourceOrigin origin,
    required int priority,
  }) {
    return HoverSource(
      id: _uuid.v4(),
      origin: origin,
      priority: priority,
      format: LyricsFormat.lrc,
    );
  }

  /// Generate a [SourceCollection] with mixed local and remote origins
  /// for a specific [SourceType], using the given distinct [priorities].
  ///
  /// At least one source will be local and at least one will be remote
  /// (when count >= 2).
  static SourceCollection randomCollectionForType({
    required SourceType type,
    required List<int> priorities,
  }) {
    final sources = <Source>[];
    for (var i = 0; i < priorities.length; i++) {
      final origin = randomOrigin();
      final priority = priorities[i];
      switch (type) {
        case SourceType.display:
          sources.add(createDisplaySource(origin: origin, priority: priority));
        case SourceType.audio:
          sources.add(createAudioSource(origin: origin, priority: priority));
        case SourceType.accompaniment:
          sources.add(createAccompanimentSource(origin: origin, priority: priority));
        case SourceType.hover:
          sources.add(createHoverSource(origin: origin, priority: priority));
      }
    }

    switch (type) {
      case SourceType.display:
        return SourceCollection(
          displaySources: sources.cast<DisplaySource>(),
        );
      case SourceType.audio:
        return SourceCollection(
          audioSources: sources.cast<AudioSource>(),
        );
      case SourceType.accompaniment:
        return SourceCollection(
          accompanimentSources: sources.cast<AccompanimentSource>(),
        );
      case SourceType.hover:
        return SourceCollection(
          hoverSources: sources.cast<HoverSource>(),
        );
    }
  }

  /// Generate a [SourceCollection] with mixed sources across all types,
  /// each type having sources with mixed origins and distinct priorities.
  static SourceCollection randomMixedCollection() {
    final displayCount = 2 + _random.nextInt(4); // 2–5
    final audioCount = 2 + _random.nextInt(4);
    final accompanimentCount = 2 + _random.nextInt(4);
    final hoverCount = 2 + _random.nextInt(4);

    final displayPriorities = distinctPriorities(displayCount);
    final audioPriorities = distinctPriorities(audioCount);
    final accompanimentPriorities = distinctPriorities(accompanimentCount);
    final hoverPriorities = distinctPriorities(hoverCount);

    return SourceCollection(
      displaySources: List.generate(
        displayCount,
        (i) => createDisplaySource(
          origin: randomOrigin(),
          priority: displayPriorities[i],
        ),
      ),
      audioSources: List.generate(
        audioCount,
        (i) => createAudioSource(
          origin: randomOrigin(),
          priority: audioPriorities[i],
        ),
      ),
      accompanimentSources: List.generate(
        accompanimentCount,
        (i) => createAccompanimentSource(
          origin: randomOrigin(),
          priority: accompanimentPriorities[i],
        ),
      ),
      hoverSources: List.generate(
        hoverCount,
        (i) => createHoverSource(
          origin: randomOrigin(),
          priority: hoverPriorities[i],
        ),
      ),
    );
  }
}

void main() {
  group(
    'Priority-Based Source Selection with Remote Origins Property Tests '
    '(Task 8.3)',
    () {
      // ======================================================================
      // Feature: library-sharing, Property 9: Priority-based source selection
      // with remote origins
      // **Validates: Requirements 4.6**
      //
      // For any SourceCollection containing a mix of local and remote sources
      // with distinct priority values, the source selection algorithm should
      // return the source with the lowest priority number, regardless of
      // whether its origin is LocalFileOrigin, UrlOrigin, or
      // RemoteSourceOrigin.
      // ======================================================================

      test(
        'Property 9: getActiveSource returns the source with the lowest '
        'priority number for each source type, regardless of origin type',
        () {
          const iterations = 100;

          for (var i = 0; i < iterations; i++) {
            final collection =
                _PrioritySelectionGenerators.randomMixedCollection();

            for (final type in SourceType.values) {
              final selected = collection.getActiveSource(type);

              // Get the expected source: the one with the lowest priority
              List<Source> sources;
              switch (type) {
                case SourceType.display:
                  sources = collection.displaySources;
                case SourceType.audio:
                  sources = collection.audioSources;
                case SourceType.accompaniment:
                  sources = collection.accompanimentSources;
                case SourceType.hover:
                  sources = collection.hoverSources;
              }

              expect(
                sources,
                isNotEmpty,
                reason:
                    'Iteration $i: sources for ${type.name} should not be '
                    'empty',
              );

              // Find the minimum priority source
              final minPriority = sources
                  .map((s) => s.priority)
                  .reduce((a, b) => a < b ? a : b);
              final expectedSource =
                  sources.firstWhere((s) => s.priority == minPriority);

              expect(
                selected,
                isNotNull,
                reason:
                    'Iteration $i: getActiveSource(${type.name}) should not '
                    'return null when sources exist',
              );

              expect(
                selected!.priority,
                equals(minPriority),
                reason:
                    'Iteration $i, ${type.name}: selected source priority '
                    '${selected.priority} should equal minimum priority '
                    '$minPriority. Origins: '
                    '${sources.map((s) => '${s.origin.runtimeType}(p=${s.priority})').join(', ')}',
              );

              expect(
                selected.id,
                equals(expectedSource.id),
                reason:
                    'Iteration $i, ${type.name}: selected source should be '
                    'the one with the lowest priority number',
              );
            }
          }
        },
      );

      test(
        'Property 9: Selection is origin-agnostic — a RemoteSourceOrigin '
        'source with the lowest priority is selected over local sources',
        () {
          const iterations = 100;

          for (var i = 0; i < iterations; i++) {
            // For each source type, create a collection where the
            // RemoteSourceOrigin source has the lowest priority
            for (final type in SourceType.values) {
              final priorities =
                  _PrioritySelectionGenerators.distinctPriorities(
                    3 + Random().nextInt(4),
                  );
              priorities.sort();
              final lowestPriority = priorities.first;

              // Create sources: the lowest priority one gets a remote origin,
              // the rest get local or URL origins
              final sources = <Source>[];
              for (var j = 0; j < priorities.length; j++) {
                final origin = j == 0
                    ? _PrioritySelectionGenerators.randomRemoteSourceOrigin()
                    : (Random().nextBool()
                        ? _PrioritySelectionGenerators.randomLocalFileOrigin()
                        : _PrioritySelectionGenerators.randomUrlOrigin());
                final priority = priorities[j];

                switch (type) {
                  case SourceType.display:
                    sources.add(
                      _PrioritySelectionGenerators.createDisplaySource(
                        origin: origin,
                        priority: priority,
                      ),
                    );
                  case SourceType.audio:
                    sources.add(
                      _PrioritySelectionGenerators.createAudioSource(
                        origin: origin,
                        priority: priority,
                      ),
                    );
                  case SourceType.accompaniment:
                    sources.add(
                      _PrioritySelectionGenerators.createAccompanimentSource(
                        origin: origin,
                        priority: priority,
                      ),
                    );
                  case SourceType.hover:
                    sources.add(
                      _PrioritySelectionGenerators.createHoverSource(
                        origin: origin,
                        priority: priority,
                      ),
                    );
                }
              }

              // Build collection for this type
              SourceCollection collection;
              switch (type) {
                case SourceType.display:
                  collection = SourceCollection(
                    displaySources: sources.cast<DisplaySource>(),
                  );
                case SourceType.audio:
                  collection = SourceCollection(
                    audioSources: sources.cast<AudioSource>(),
                  );
                case SourceType.accompaniment:
                  collection = SourceCollection(
                    accompanimentSources: sources.cast<AccompanimentSource>(),
                  );
                case SourceType.hover:
                  collection = SourceCollection(
                    hoverSources: sources.cast<HoverSource>(),
                  );
              }

              final selected = collection.getActiveSource(type);

              expect(
                selected,
                isNotNull,
                reason:
                    'Iteration $i, ${type.name}: getActiveSource should not '
                    'return null',
              );

              expect(
                selected!.priority,
                equals(lowestPriority),
                reason:
                    'Iteration $i, ${type.name}: selected source should have '
                    'the lowest priority $lowestPriority, got '
                    '${selected.priority}',
              );

              expect(
                selected.origin,
                isA<RemoteSourceOrigin>(),
                reason:
                    'Iteration $i, ${type.name}: selected source should have '
                    'RemoteSourceOrigin since it has the lowest priority',
              );
            }
          }
        },
      );

      test(
        'Property 9: Selection is origin-agnostic — a LocalFileOrigin '
        'source with the lowest priority is selected over remote sources',
        () {
          const iterations = 100;

          for (var i = 0; i < iterations; i++) {
            for (final type in SourceType.values) {
              final priorities =
                  _PrioritySelectionGenerators.distinctPriorities(
                    3 + Random().nextInt(4),
                  );
              priorities.sort();
              final lowestPriority = priorities.first;

              // Create sources: the lowest priority one gets a local origin,
              // the rest get remote origins
              final sources = <Source>[];
              for (var j = 0; j < priorities.length; j++) {
                final origin = j == 0
                    ? _PrioritySelectionGenerators.randomLocalFileOrigin()
                    : _PrioritySelectionGenerators.randomRemoteSourceOrigin();
                final priority = priorities[j];

                switch (type) {
                  case SourceType.display:
                    sources.add(
                      _PrioritySelectionGenerators.createDisplaySource(
                        origin: origin,
                        priority: priority,
                      ),
                    );
                  case SourceType.audio:
                    sources.add(
                      _PrioritySelectionGenerators.createAudioSource(
                        origin: origin,
                        priority: priority,
                      ),
                    );
                  case SourceType.accompaniment:
                    sources.add(
                      _PrioritySelectionGenerators.createAccompanimentSource(
                        origin: origin,
                        priority: priority,
                      ),
                    );
                  case SourceType.hover:
                    sources.add(
                      _PrioritySelectionGenerators.createHoverSource(
                        origin: origin,
                        priority: priority,
                      ),
                    );
                }
              }

              SourceCollection collection;
              switch (type) {
                case SourceType.display:
                  collection = SourceCollection(
                    displaySources: sources.cast<DisplaySource>(),
                  );
                case SourceType.audio:
                  collection = SourceCollection(
                    audioSources: sources.cast<AudioSource>(),
                  );
                case SourceType.accompaniment:
                  collection = SourceCollection(
                    accompanimentSources: sources.cast<AccompanimentSource>(),
                  );
                case SourceType.hover:
                  collection = SourceCollection(
                    hoverSources: sources.cast<HoverSource>(),
                  );
              }

              final selected = collection.getActiveSource(type);

              expect(
                selected,
                isNotNull,
                reason:
                    'Iteration $i, ${type.name}: getActiveSource should not '
                    'return null',
              );

              expect(
                selected!.priority,
                equals(lowestPriority),
                reason:
                    'Iteration $i, ${type.name}: selected source should have '
                    'the lowest priority $lowestPriority, got '
                    '${selected.priority}',
              );

              expect(
                selected.origin,
                isA<LocalFileOrigin>(),
                reason:
                    'Iteration $i, ${type.name}: selected source should have '
                    'LocalFileOrigin since it has the lowest priority',
              );
            }
          }
        },
      );
    },
  );
}
