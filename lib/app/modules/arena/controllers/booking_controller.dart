import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:hash/core/repositories/remote/remote_repo_interface.dart';
import 'package:hash/core/service_locator.dart';

class BookingController extends GetxController with WidgetsBindingObserver {
  final isLoading = false.obs;
  final slots = <Map<String, dynamic>>[].obs; // Holds fetched slots
  final userBookings = <Map<String, dynamic>>[].obs; // Holds user bookings
  final selectedSlots = RxMap<int, List<int>>(
    {},
  ); // Holds selected slots per PC

  final _remoteRepo = locator<RemoteRepoInterface>();

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    fetchUserBookings(); // Fetch bookings directly
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }

  /// Catches a missed booking_delayed push.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) fetchUserBookings(silent: true);
  }

  /// Clear all selected slots
  void clearSelectedSlots() {
    selectedSlots.clear();
  }

  /// Filter and sort time slots based on start time
  List<Map<String, dynamic>> filterAndSortTimeSlots(List<Map<String, dynamic>> rawSlots) {
    try {
      // Filter out slots that are not available
      final availableSlots = rawSlots.where((slot) {
        final bool isAvailable = slot['is_available'] ?? slot['isAvailable'] ?? true;
        return isAvailable;
      }).toList();

      // Sort slots by start time
      availableSlots.sort((a, b) {
        final startTimeA = a['start_time'] ?? '';
        final startTimeB = b['start_time'] ?? '';
        
        // Parse time strings (format: "HH:mm:ss")
        final timeA = _parseTimeString(startTimeA);
        final timeB = _parseTimeString(startTimeB);
        
        return timeA.compareTo(timeB);
      });

      // Log the filtered and sorted slots for debugging
      print('Filtered and sorted ${availableSlots.length} slots out of ${rawSlots.length} total slots');
      for (var slot in availableSlots.take(3)) {
        print('Slot: ${slot['start_time']} - ${slot['end_time']}, Available: ${slot['available_slot']}');
      }

      return availableSlots;
    } catch (e) {
      print('Error filtering and sorting slots: $e');
      return rawSlots; // Return original list if error occurs
    }
  }

  /// Parse time string to DateTime for comparison
  DateTime _parseTimeString(String timeStr) {
    try {
      if (timeStr.isEmpty) {
        return DateTime(2000, 1, 1, 0, 0);
      }
      
      final parts = timeStr.split(':');
      if (parts.length >= 2) {
        final hour = int.parse(parts[0]);
        final minute = int.parse(parts[1]);
        
        // Validate hour and minute ranges
        if (hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59) {
          return DateTime(2000, 1, 1, hour, minute); // Use arbitrary date for time comparison
        }
      }
    } catch (e) {
      print('Error parsing time string: $timeStr, error: $e');
    }
    return DateTime(2000, 1, 1, 0, 0); // Default to midnight if parsing fails
  }

  /// Check if a slot is available based on current time
  bool isSlotAvailableNow(Map<String, dynamic> slot) {
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      // Parse slot start time
      final startTimeStr = slot['start_time'] ?? '';
      final startTimeParts = startTimeStr.split(':');
      if (startTimeParts.length < 2) {
        return true; // If can't parse, assume available
      }

      final startHour = int.parse(startTimeParts[0]);
      final startMinute = int.parse(startTimeParts[1]);
      final slotStartTime = today.add(
        Duration(hours: startHour, minutes: startMinute),
      );

      // Add a buffer of 15 minutes - slots within 15 minutes of current time are not available
      final bufferTime = now.add(const Duration(minutes: 15));

      // If slot start time is in the past or within buffer time, it's not available
      if (slotStartTime.isBefore(bufferTime)) {
        return false;
      }

      return true;
    } catch (e) {
      return true; // Default to available if error
    }
  }

  /// Get filtered and sorted slots based on availability and time
  List<Map<String, dynamic>> getFilteredSlots(String selectedDate) {
    try {
      final isCurrentDate = selectedDate == _getCurrentDateString();
      
      return slots.where((slot) {
        // First check if slot is available from API
        final bool isAvailable = slot['is_available'] ?? slot['isAvailable'] ?? true;
        
        // Then check if slot is available based on current time (only for current date)
        final bool isTimeAvailable = isCurrentDate ? isSlotAvailableNow(slot) : true;
        
        // Also check if there are actually available consoles for this slot
        final int availableConsoles = slot['available_slot'] ?? 
                                    slot['availableSlot'] ?? 
                                    slot['available_slots'] ?? 0;
        
        return isAvailable && isTimeAvailable && availableConsoles > 0;
      }).toList();
    } catch (e) {
      print('Error getting filtered slots: $e');
      return slots.toList();
    }
  }

  /// Get total available consoles from filtered slots
  int getTotalAvailableConsoles(String selectedDate) {
    try {
      final availableSlots = getFilteredSlots(selectedDate);
      return availableSlots.fold<int>(
        0,
        (sum, slot) {
          final int availableConsoles = slot['available_slot'] ??
                                      slot['availableSlot'] ??
                                      slot['available_slots'] ??
                                      0;
          return sum + availableConsoles;
        },
      );
    } catch (e) {
      print('Error calculating total available consoles: $e');
      return 0;
    }
  }

  /// Get current date string in yyyyMMdd format
  String _getCurrentDateString() {
    final now = DateTime.now();
    return '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
  }

  /// Get the original index of a slot in the main slots list
  int getOriginalSlotIndex(Map<String, dynamic> slot) {
    try {
      return slots.indexWhere((s) => s['slot_id'] == slot['slot_id'] || s['id'] == slot['id']);
    } catch (e) {
      print('Error getting original slot index: $e');
      return 0;
    }
  }

  Future<void> fetchSlots({
    required int vendorId,
    required int gameId,
    required String date, // e.g., '20250519'
  }) async {
    _setLoading(true);
    try {
      final slotList = await _remoteRepo.fetchSlots(
        vendorId: vendorId,
        gameId: gameId,
        date: date,
      );

      // Filter and sort the slots based on start time
      final filteredAndSortedSlots = filterAndSortTimeSlots(slotList);
      slots.assignAll(filteredAndSortedSlots);
    } catch (e) {
      _logError('Error fetching slots: $e');
      slots.clear();
    } finally {
      _setLoading(false);
    }
  }

  /// Create a booking
  Future<Map<String, dynamic>> createBooking({
    required int slotId,
    required int gameId,
  }) async {
    _setLoading(true);
    try {
      final result = await _remoteRepo.createBooking(
        slotId: slotId,
        gameId: gameId,
      );
      return result;
    } catch (e) {
      return {"success": false, "message": "Error: $e"};
    } finally {
      _setLoading(false);
    }
  }

  /// Last delay push time; later fetches reuse it so a racing resume refetch
  /// can't bring back the server's cached pre-delay list.
  String? _cacheBust;

  /// Fetch bookings for the current user.
  /// [silent] refreshes in the background: no loader, and the list is kept
  /// if the call fails. [cacheBust] skips the server cache after a push.
  Future<void> fetchUserBookings({
    bool silent = false,
    String? cacheBust,
  }) async {
    if (cacheBust != null) _cacheBust = cacheBust;
    if (!silent) _setLoading(true);
    try {
      final bookings =
          await _remoteRepo.fetchUserBookings(cacheBust: _cacheBust);
      userBookings.assignAll(bookings);
    } catch (e) {
      _logError('Error fetching bookings: $e');
      if (!silent) userBookings.clear();
    } finally {
      if (!silent) _setLoading(false);
    }
  }

  /// Set loading state
  void _setLoading(bool value) {
    isLoading.value = value;
  }

  /// Log errors
  void _logError(String message) {
    print(message);
  }
}
