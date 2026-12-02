/// 一条搜索建议。与具体平台无关，任何导入平台都能生成。
class SearchSuggestion {
  const SearchSuggestion({required this.text, required this.type});

  final String text;
  final String type;

  @override
  bool operator ==(Object other) =>
      other is SearchSuggestion && other.text == text && other.type == type;

  @override
  int get hashCode => Object.hash(text, type);
}
