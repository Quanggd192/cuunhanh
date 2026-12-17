# Thứ tự một request đi qua: Middleware → Guard → Interceptor (trước) → Pipe → Handler → Interceptor (sau) → Exception Filter (khi có lỗi).

## Vai trò của từng lớp: 
- middleware
- guard để phân quyền, 
- pipe để validate và transform, 
- interceptor để log hoặc bọc response, 
- filter để định dạng lỗi

## Thứ tự lifecycle: 
_________________________________________________________________________________________
|   Middleware -> guard -> interceptor (trước) -> pipe -> handler -> interceptor (sau)  |
|_______________________________________________________________________________________|
                                |
                                V
                        Filter (Nếu có lỗi)
                                   

## Có ba cấp gắn là global, controller và method:
- app.useGlobalX() khác provider APP_PIPE / APP_FILTER / APP_INTERCEPTOR ở đâu (cách dùng provider thì inject được dependency)
Middleware khác interceptor ở đâu (middleware không biết handler nào sẽ chạy)
Câu tự trả lời: "Giải thích request lifecycle của NestJS"

