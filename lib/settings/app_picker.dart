import 'package:flutter/material.dart';

import '../main.dart';

typedef InstalledApp = ({String name, String package});

/// Searchable list of installed apps. Returns the one tapped.
Future<InstalledApp?> pickApp(BuildContext context, String title, List<InstalledApp> apps) =>
    showModalBottomSheet<InstalledApp>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) {
        var query = '';
        return StatefulBuilder(
          builder: (context, setSheet) {
            final matches = apps.where((a) => a.name.toLowerCase().contains(query)).toList();
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
                child: SizedBox(
                  height: MediaQuery.of(context).size.height * .65,
                  child: Column(
                    children: [
                      Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
                        child: TextField(
                          decoration: deco('Search apps', Icons.search_rounded),
                          onChanged: (value) => setSheet(() => query = value.trim().toLowerCase()),
                        ),
                      ),
                      Expanded(
                        child: matches.isEmpty
                            ? const Center(child: Text('No apps found'))
                            : ListView.builder(
                                itemCount: matches.length,
                                itemBuilder: (context, i) => ListTile(
                                  leading: const Icon(Icons.apps_rounded, color: primary),
                                  title: Text(matches[i].name),
                                  onTap: () => Navigator.pop(sheet, matches[i]),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
