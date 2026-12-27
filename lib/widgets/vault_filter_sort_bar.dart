import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_filter_sort.dart';
import 'package:kurs_converter/services/locale_service.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

class FilterChipOption<T> {
  const FilterChipOption({
    required this.value,
    required this.label,
    this.chipKey,
  });

  final T value;
  final String label;
  final Key? chipKey;
}

/// Reusable dark-vault Filter & Sort bar shared across Gallery, Documents,
/// and Private Folders so users enjoy consistent filtering and sorting everywhere.
class VaultFilterSortBar<T> extends StatelessWidget {
  const VaultFilterSortBar({
    super.key,
    required this.language,
    required this.sortOrder,
    required this.onSortChanged,
    this.filterOptions = const [],
    this.selectedFilter,
    this.onFilterChanged,
    this.sortOptions = VaultSortOrder.values,
    this.sortButtonKey,
  });

  final AppLanguage language;
  final VaultSortOrder sortOrder;
  final ValueChanged<VaultSortOrder> onSortChanged;
  final List<FilterChipOption<T>> filterOptions;
  final T? selectedFilter;
  final ValueChanged<T>? onFilterChanged;
  final List<VaultSortOrder> sortOptions;
  final Key? sortButtonKey;

  static String sortLabel(AppStrings s, VaultSortOrder order) {
    switch (order) {
      case VaultSortOrder.dateNewest:
        return s.sortDateNewest;
      case VaultSortOrder.dateOldest:
        return s.sortDateOldest;
      case VaultSortOrder.sizeLargest:
        return s.sortSizeLargest;
      case VaultSortOrder.sizeSmallest:
        return s.sortSizeSmallest;
      case VaultSortOrder.fileType:
        return s.sortFileType;
      case VaultSortOrder.nameAsc:
        return s.sortNameAsc;
    }
  }

  static IconData sortIcon(VaultSortOrder order) {
    switch (order) {
      case VaultSortOrder.dateNewest:
        return Icons.schedule_rounded;
      case VaultSortOrder.dateOldest:
        return Icons.history_rounded;
      case VaultSortOrder.sizeLargest:
        return Icons.arrow_downward_rounded;
      case VaultSortOrder.sizeSmallest:
        return Icons.arrow_upward_rounded;
      case VaultSortOrder.fileType:
        return Icons.category_outlined;
      case VaultSortOrder.nameAsc:
        return Icons.sort_by_alpha_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings(language);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: const BoxDecoration(
        color: Color(0xFF131F33),
        border: Border(bottom: BorderSide(color: Color(0xFF223350))),
      ),
      child: Row(
        children: [
          if (filterOptions.isNotEmpty)
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: filterOptions.map((opt) {
                    final selected = opt.value == selectedFilter;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Material(
                        color: selected
                            ? AppTheme.primaryBlue
                            : const Color(0xFF1B2B46),
                        borderRadius: BorderRadius.circular(18),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: opt.chipKey,
                          onTap: () => onFilterChanged?.call(opt.value),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 6,
                            ),
                            child: Text(
                              opt.label,
                              style: TextStyle(
                                color: selected ? Colors.white : Colors.white70,
                                fontSize: 12,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            )
          else
            const Spacer(),
          const SizedBox(width: 6),
          PopupMenuButton<VaultSortOrder>(
            key: sortButtonKey ?? const Key('vault_sort_button'),
            color: const Color(0xFF1A2942),
            onSelected: onSortChanged,
            tooltip: s.sortButtonLabel,
            itemBuilder: (_) => sortOptions
                .map(
                  (order) => PopupMenuItem<VaultSortOrder>(
                    key: Key('sort_option_${order.name}'),
                    value: order,
                    child: Row(
                      children: [
                        Icon(
                          sortIcon(order),
                          size: 18,
                          color: order == sortOrder
                              ? const Color(0xFF64B5F6)
                              : Colors.white70,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            sortLabel(s, order),
                            style: TextStyle(
                              color: order == sortOrder
                                  ? const Color(0xFF90CAF9)
                                  : Colors.white,
                              fontWeight: order == sortOrder
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                        if (order == sortOrder)
                          const Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: Color(0xFF64B5F6),
                          ),
                      ],
                    ),
                  ),
                )
                .toList(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF1B2B46),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFF334C75)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.sort_rounded,
                    size: 16,
                    color: Color(0xFF90CAF9),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    sortLabel(s, sortOrder),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
